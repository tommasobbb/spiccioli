"""Transfers to a manual account (case 2): a split says where the money went, and the device
sends the generated other half. The two halves point to each other."""

from dataclasses import replace
from decimal import Decimal
from uuid import UUID, uuid7

from sqlalchemy.orm import Session

from spiccioli.db.models import Account, Movement, User
from spiccioli.domain.account import AccountType, Feed
from spiccioli.domain.movement import ClassifiedBy, MovementStatus, Origin, Review, SplitKind
from spiccioli.services.changes import pull_changes, splits_versions
from spiccioli.services.mutations import (
    DeleteMovement,
    ManualFacts,
    MergeMovements,
    Outcome,
    Rejection,
    ReplaceSplits,
    SplitDraft,
    UpsertGeneratedMovement,
)
from tests.conftest import NOW
from tests.services.test_push import live_splits, push
from tests.services.test_push_manual import DAY, bank_account, cash, from_bank, typed


def withdrawal(
    movement: Movement, to: Account, *, fee: str = "-2.00", transfer: str = "-200.00"
) -> tuple[ReplaceSplits, SplitDraft]:
    """The 202 € withdrawal: 200 € moved to `to`, 2 € of fee."""
    moved = SplitDraft(
        uuid7(), Decimal(transfer), SplitKind.TRANSFER, ClassifiedBy.USER, transfer_account_id=to.id
    )
    paid = SplitDraft(uuid7(), Decimal(fee), SplitKind.EXPENSE, ClassifiedBy.USER)
    return ReplaceSplits(uuid7(), movement.id, 1, (moved, paid)), moved


def half(
    source: Movement,
    to: Account,
    amount: str = "200.00",
    *,
    movement_id: UUID | None = None,
    base: int = 0,
    back_to: UUID | None = None,
) -> UpsertGeneratedMovement:
    """The other half, as the Core generates it: opposite amount, a transfer back."""
    return UpsertGeneratedMovement(
        uuid7(),
        movement_id or uuid7(),
        source.id,
        ManualFacts(to.id, source.date, Decimal(amount), source.counterparty, "Prelievo"),
        base,
        (
            SplitDraft(
                uuid7(),
                Decimal(amount),
                SplitKind.TRANSFER,
                ClassifiedBy.AUTO,
                transfer_account_id=back_to or source.account_id,
            ),
        ),
    )


def test_a_withdrawal_puts_the_money_on_cash(db: Session, user: User) -> None:
    wallet = cash(db, user)
    atm = from_bank(db, user, bank_account(db, user), "-202.00")
    splits, _ = withdrawal(atm, wallet)
    generated = half(atm, wallet)

    results = push(db, user, splits, generated)

    assert [r.outcome for r in results] == [Outcome.APPLIED, Outcome.APPLIED]
    other = db.get_one(Movement, generated.movement_id)
    assert (other.account_id, other.amount, other.origin) == (
        wallet.id,
        Decimal("200.00"),
        Origin.GENERATED,
    )
    assert (other.status, other.booking_date, other.review) == (
        MovementStatus.BOOKED,
        atm.date,
        Review.SEEN,
    )
    assert (atm.transfer_with, other.transfer_with) == (other.id, atm.id)
    assert {s.transfer_account_id for s in live_splits(db, atm)} == {wallet.id, None}
    [back] = live_splits(db, other)
    assert (back.kind, back.transfer_account_id) == (SplitKind.TRANSFER, atm.account_id)


def test_both_devices_generating_the_same_half_is_harmless(db: Session, user: User) -> None:
    wallet = cash(db, user)
    atm = from_bank(db, user, bank_account(db, user), "-202.00")
    splits, _ = withdrawal(atm, wallet)
    generated = half(atm, wallet)
    push(db, user, splits, generated)

    [again] = push(db, user, generated)

    assert again.outcome is Outcome.APPLIED


def test_the_half_follows_a_new_amount(db: Session, user: User) -> None:
    wallet = cash(db, user)
    atm = from_bank(db, user, bank_account(db, user), "-202.00")
    splits, _ = withdrawal(atm, wallet)
    generated = half(atm, wallet)
    push(db, user, splits, generated)
    other = db.get_one(Movement, generated.movement_id)
    fewer, _ = withdrawal(atm, wallet, fee="-52.00", transfer="-150.00")
    fewer = ReplaceSplits(fewer.id, atm.id, splits_version(db, atm), fewer.splits)
    smaller = half(atm, wallet, "150.00", movement_id=other.id, base=splits_version(db, other))

    results = push(db, user, fewer, smaller)

    assert [r.outcome for r in results] == [Outcome.APPLIED, Outcome.APPLIED]
    assert db.get_one(Movement, generated.movement_id).amount == Decimal("150.00")


def test_a_half_without_its_transfer_split_is_rejected(db: Session, user: User) -> None:
    wallet = cash(db, user)
    atm = from_bank(db, user, bank_account(db, user), "-202.00")
    splits, _ = withdrawal(atm, wallet)
    push(db, user, splits)

    [wrong_amount, not_back] = push(
        db, user, half(atm, wallet, "202.00"), half(atm, wallet, back_to=wallet.id)
    )

    assert wrong_amount.rejection is Rejection.NO_TRANSFER_SPLIT
    assert not_back.rejection is Rejection.NO_TRANSFER_SPLIT


def test_only_a_manual_account_gets_a_generated_half(db: Session, user: User) -> None:
    card = bank_account(db, user)
    savings = bank_account(db, user)
    atm = from_bank(db, user, card, "-202.00")
    splits, _ = withdrawal(atm, savings)
    push(db, user, splits)

    [result] = push(db, user, half(atm, savings))

    assert result.rejection is Rejection.NOT_MANUAL


def test_a_card_top_up_puts_the_money_on_paypal(db: Session, user: User) -> None:
    # Case 3: PayPal never reports the top-up, so the device generates it, in euro (the
    # account's currency is `XXX`, none).
    wallet = paypal(db, user)
    card = from_bank(db, user, bank_account(db, user), "-30.00")
    to_paypal = top_up(card, wallet)
    generated = half(card, wallet, "30.00")

    results = push(db, user, to_paypal, generated)

    assert [r.outcome for r in results] == [Outcome.APPLIED, Outcome.APPLIED]
    other = db.get_one(Movement, generated.movement_id)
    assert (other.account_id, other.amount, other.currency, other.base_amount) == (
        wallet.id,
        Decimal("30.00"),
        "EUR",
        Decimal("30.00"),
    )
    assert (card.transfer_with, other.transfer_with) == (other.id, card.id)


def test_a_bank_account_that_is_not_a_wallet_gets_no_half(db: Session, user: User) -> None:
    card = from_bank(db, user, bank_account(db, user), "-30.00")
    current = bank_account(db, user)
    push(db, user, top_up(card, current))

    [result] = push(db, user, half(card, current, "30.00"))

    assert result.rejection is Rejection.NOT_MANUAL


def test_a_half_on_paypal_is_only_in_the_base_currency(db: Session, user: User) -> None:
    wallet = paypal(db, user)
    card = from_bank(db, user, bank_account(db, user), "-30.00")
    card.currency = "USD"
    push(db, user, top_up(card, wallet))

    [result] = push(db, user, half(card, wallet, "30.00"))

    assert result.rejection is Rejection.UNSUPPORTED_CURRENCY
    assert card.transfer_with is None


def paypal(db: Session, user: User) -> Account:
    account = Account(
        user_id=user.id, name="PayPal", type=AccountType.WALLET, feed=Feed.BANK, currency="XXX"
    )
    db.add(account)
    db.flush()
    return account


def top_up(card: Movement, to: Account) -> ReplaceSplits:
    """The card's row is all a transfer to `to`."""
    moved = SplitDraft(
        uuid7(), card.amount, SplitKind.TRANSFER, ClassifiedBy.USER, transfer_account_id=to.id
    )
    return ReplaceSplits(uuid7(), card.id, 1, (moved,))


def test_a_generated_half_does_not_take_another_movements_id(db: Session, user: User) -> None:
    wallet = cash(db, user)
    atm = from_bank(db, user, bank_account(db, user), "-202.00")
    coffee = typed(wallet)
    splits, _ = withdrawal(atm, wallet)

    *_, result = push(db, user, coffee, splits, half(atm, wallet, movement_id=coffee.movement_id))

    assert result.rejection is Rejection.NOT_GENERATED


def test_the_generated_half_changes_only_through_its_transfer(db: Session, user: User) -> None:
    wallet = cash(db, user)
    atm = from_bank(db, user, bank_account(db, user), "-202.00")
    splits, _ = withdrawal(atm, wallet)
    generated = half(atm, wallet)
    push(db, user, splits, generated)
    other = db.get_one(Movement, generated.movement_id)

    [result] = push(
        db,
        user,
        ReplaceSplits(
            uuid7(),
            other.id,
            splits_version(db, other),
            (SplitDraft(uuid7(), Decimal("200.00"), SplitKind.INCOME, ClassifiedBy.USER),),
        ),
    )

    assert result.rejection is Rejection.GENERATED


def test_deleting_the_half_unlinks_the_transfer(db: Session, user: User) -> None:
    wallet = cash(db, user)
    atm = from_bank(db, user, bank_account(db, user), "-202.00")
    splits, _ = withdrawal(atm, wallet)
    generated = half(atm, wallet)
    push(db, user, splits, generated)

    [result] = push(db, user, DeleteMovement(uuid7(), generated.movement_id))

    assert result.outcome is Outcome.APPLIED
    assert db.get_one(Movement, generated.movement_id).deleted_at == NOW
    assert atm.transfer_with is None


def test_a_half_deleted_and_wanted_again_comes_back(db: Session, user: User) -> None:
    # The transfer pointed elsewhere for a while, then back to Cash: the device generates the
    # same half (its ids come from the split's), knowing nothing of the deleted one.
    wallet = cash(db, user)
    atm = from_bank(db, user, bank_account(db, user), "-202.00")
    splits, _ = withdrawal(atm, wallet)
    generated = half(atm, wallet)
    push(db, user, splits, generated, DeleteMovement(uuid7(), generated.movement_id))

    [result] = push(db, user, replace(generated, id=uuid7()))

    assert result.outcome is Outcome.APPLIED
    other = db.get_one(Movement, generated.movement_id)
    assert other.deleted_at is None
    assert (atm.transfer_with, other.transfer_with) == (other.id, atm.id)
    [back] = live_splits(db, other)
    assert back.id == generated.splits[0].id
    assert result.splits_version == splits_versions(db, [other.id])[other.id]


def test_a_deleted_half_stays_deleted_when_it_is_refused(db: Session, user: User) -> None:
    wallet = cash(db, user)
    atm = from_bank(db, user, bank_account(db, user), "-202.00")
    splits, _ = withdrawal(atm, wallet)
    generated = half(atm, wallet)
    push(db, user, splits, generated, DeleteMovement(uuid7(), generated.movement_id))
    [moved] = generated.splits
    wrong = replace(generated, id=uuid7(), splits=(replace(moved, amount=Decimal("150.00")),))

    [result] = push(db, user, wrong)

    assert (result.outcome, result.rejection) == (
        Outcome.REJECTED,
        Rejection.SPLITS_DO_NOT_ADD_UP,
    )
    assert db.get_one(Movement, generated.movement_id).deleted_at == NOW
    assert atm.transfer_with is None


def test_the_bank_movement_itself_cannot_be_deleted(db: Session, user: User) -> None:
    atm = from_bank(db, user, bank_account(db, user), "-202.00")

    [result] = push(db, user, DeleteMovement(uuid7(), atm.id))

    assert result.rejection is Rejection.NOT_MANUAL


def test_wrong_transfer_accounts_are_rejected(db: Session, user: User) -> None:
    wallet = cash(db, user)
    card = bank_account(db, user)
    atm = from_bank(db, user, card, "-202.00")

    def block(kind: SplitKind, to: UUID, other_to: UUID | None = None) -> ReplaceSplits:
        """101 € going to `to` as `kind`, and 101 € more (to `other_to`, if a transfer)."""
        first = SplitDraft(
            uuid7(), Decimal("-101.00"), kind, ClassifiedBy.USER, transfer_account_id=to
        )
        rest = SplitDraft(
            uuid7(),
            Decimal("-101.00"),
            SplitKind.TRANSFER if other_to else SplitKind.EXPENSE,
            ClassifiedBy.USER,
            transfer_account_id=other_to,
        )
        return ReplaceSplits(uuid7(), atm.id, 1, (first, rest))

    results = push(
        db,
        user,
        block(SplitKind.EXPENSE, wallet.id),
        block(SplitKind.TRANSFER, card.id),
        block(SplitKind.TRANSFER, wallet.id, bank_account(db, user).id),
        block(SplitKind.TRANSFER, uuid7()),
    )

    assert [r.rejection for r in results] == [
        Rejection.TRANSFER_ACCOUNT_NOT_A_TRANSFER,
        Rejection.TRANSFER_TO_SAME_ACCOUNT,
        Rejection.MORE_THAN_ONE_TRANSFER_ACCOUNT,
        Rejection.ACCOUNT_NOT_FOUND,
    ]


def test_devices_pull_both_halves_and_the_transfer_account(db: Session, user: User) -> None:
    wallet = cash(db, user)
    atm = from_bank(db, user, bank_account(db, user), "-202.00")
    splits, moved = withdrawal(atm, wallet)
    generated = half(atm, wallet)
    push(db, user, splits, generated)

    changes = pull_changes(db, user, since=0, limit=100)

    links = {m.id: m.transfer_with for m in changes.movements}
    assert links == {atm.id: generated.movement_id, generated.movement_id: atm.id}
    accounts = {s.id: s.transfer_account_id for s in changes.splits[atm.id]}
    assert accounts[moved.id] == wallet.id


def test_a_merge_keeps_the_transfer_of_the_withdrawal_i_typed(db: Session, user: User) -> None:
    # I typed the withdrawal (as a transfer to cash) before the bank's row arrived.
    wallet = cash(db, user)
    card = bank_account(db, user)
    to_cash = SplitDraft(
        uuid7(),
        Decimal("-200.00"),
        SplitKind.TRANSFER,
        ClassifiedBy.USER,
        transfer_account_id=wallet.id,
    )
    mine = replace(typed(card, "-200.00"), splits=(to_cash,))
    push(db, user, mine)
    typed_atm = db.get_one(Movement, mine.movement_id)
    generated = half(typed_atm, wallet)
    push(db, user, generated)
    bank = from_bank(db, user, card, "-200.00")

    [result] = push(db, user, MergeMovements(uuid7(), typed_atm.id, bank.id))

    assert result.outcome is Outcome.APPLIED
    other = db.get_one(Movement, generated.movement_id)
    assert (typed_atm.transfer_with, other.transfer_with) == (other.id, typed_atm.id)
    assert typed_atm.date == bank.date  # the bank's facts, my transfer
    assert typed_atm.date > DAY


def splits_version(db: Session, movement: Movement) -> int:
    return splits_versions(db, [movement.id])[movement.id]
