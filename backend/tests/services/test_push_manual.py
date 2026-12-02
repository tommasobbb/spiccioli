"""Manual accounts, movements I type, counted balances, and merging a typed movement with the
bank's row (case 4)."""

import datetime as dt
from decimal import Decimal
from uuid import UUID, uuid7

from sqlalchemy import select
from sqlalchemy.orm import Session

from spiccioli.db.models import Account, BalanceSnapshot, Movement, SourceRecord, Split, User
from spiccioli.domain.account import AccountType, Feed
from spiccioli.domain.bank_row import RowStatus
from spiccioli.domain.movement import ClassifiedBy, MovementStatus, Origin, Review, SplitKind
from spiccioli.services.accounts import seed_default_accounts
from spiccioli.services.changes import pull_changes
from spiccioli.services.mutations import (
    AddBalanceSnapshot,
    DeleteMovement,
    ManualFacts,
    MergeMovements,
    Outcome,
    Rejection,
    RenameAccount,
    SplitDraft,
    UpsertAccount,
    UpsertManualMovement,
)
from tests.conftest import NOW
from tests.services.test_push import live_splits, push

DAY = dt.date(2026, 11, 20)


def cash(db: Session, user: User) -> Account:
    seed_default_accounts(db, user)
    return db.scalars(select(Account).where(Account.user_id == user.id)).one()


def typed(
    account: Account,
    amount: str = "-5.00",
    *,
    movement_id: UUID | None = None,
    base: int = 0,
    split_id: UUID | None = None,
    kind: SplitKind | None = SplitKind.EXPENSE,
    counterparty: str | None = "Bar",
    date: dt.date = DAY,
) -> UpsertManualMovement:
    return UpsertManualMovement(
        uuid7(),
        movement_id or uuid7(),
        ManualFacts(account.id, date, Decimal(amount), counterparty, "Caffè"),
        base,
        (SplitDraft(split_id or uuid7(), Decimal(amount), kind, ClassifiedBy.USER),),
    )


def bank_account(db: Session, user: User) -> Account:
    account = Account(
        user_id=user.id, name="Conto", type=AccountType.CURRENT, feed=Feed.BANK, currency="EUR"
    )
    db.add(account)
    db.flush()
    return account


def from_bank(db: Session, user: User, account: Account, amount: str = "-5.00") -> Movement:
    record = SourceRecord(
        user_id=user.id,
        account_id=account.id,
        raw={"x": 1},
        entry_reference=str(uuid7()),
        fingerprint=str(uuid7()),
        status=RowStatus.BOOKED,
        first_seen_at=NOW,
        last_seen_at=NOW,
    )
    db.add(record)
    db.flush()
    movement = Movement(
        user_id=user.id,
        account_id=account.id,
        source_record_id=record.id,
        date=DAY + dt.timedelta(days=1),
        booking_date=DAY + dt.timedelta(days=2),
        amount=Decimal(amount),
        currency="EUR",
        base_amount=Decimal(amount),
        counterparty="BAR MARIO SRL",
        description="POS 1234 BAR MARIO",
        status=MovementStatus.BOOKED,
        origin=Origin.SOURCE,
        review=Review.NEW,
    )
    movement.splits.append(
        Split(
            user_id=user.id,
            amount=Decimal(amount),
            currency="EUR",
            kind=None,
            classified_by=ClassifiedBy.AUTO,
        )
    )
    db.add(movement)
    db.flush()
    return movement


# --- the cash account -------------------------------------------------------------------------


def test_every_user_has_a_cash_account_once(db: Session, user: User) -> None:
    assert seed_default_accounts(db, user) == 1
    assert seed_default_accounts(db, user) == 0

    account = cash(db, user)
    assert (account.key, account.name, account.type, account.feed) == (
        "cash",
        None,
        AccountType.CASH,
        Feed.MANUAL,
    )


# --- manual accounts --------------------------------------------------------------------------


def test_a_manual_account_is_created_in_the_base_currency(db: Session, user: User) -> None:
    mutation = UpsertAccount(uuid7(), uuid7(), " Buoni Edenred ", AccountType.MEAL_VOUCHERS, False)

    [result] = push(db, user, mutation)

    assert result.outcome is Outcome.APPLIED
    account = db.get_one(Account, mutation.account_id)
    assert (account.name, account.feed, account.currency) == ("Buoni Edenred", Feed.MANUAL, "EUR")


def test_the_cash_account_can_be_renamed_and_archived(db: Session, user: User) -> None:
    account = cash(db, user)

    push(db, user, UpsertAccount(uuid7(), account.id, "Portafoglio", AccountType.CASH, True))

    assert (account.name, account.archived_at) == ("Portafoglio", NOW)


def test_cash_is_tracked_until_i_say_otherwise(db: Session, user: User) -> None:
    account = cash(db, user)
    assert account.tracked

    push(db, user, UpsertAccount(uuid7(), account.id, None, AccountType.CASH, False, False))
    assert not account.tracked

    push(db, user, UpsertAccount(uuid7(), account.id, None, AccountType.CASH, False))
    assert account.tracked


def test_only_cash_can_be_untracked(db: Session, user: User) -> None:
    mutation = UpsertAccount(uuid7(), uuid7(), "Buoni", AccountType.MEAL_VOUCHERS, False, False)

    [result] = push(db, user, mutation)

    assert result.rejection is Rejection.UNTRACKED_NOT_CASH


def test_a_manual_account_keeps_its_type(db: Session, user: User) -> None:
    account = cash(db, user)

    [result] = push(db, user, UpsertAccount(uuid7(), account.id, None, AccountType.OTHER, False))

    assert result.rejection is Rejection.TYPE_CHANGED


def test_bank_accounts_are_not_edited_as_manual_ones(db: Session, user: User) -> None:
    account = bank_account(db, user)

    [result] = push(db, user, UpsertAccount(uuid7(), account.id, "X", AccountType.CURRENT, False))

    assert result.rejection is Rejection.NOT_MANUAL


def test_any_account_can_be_renamed_and_blank_is_the_default_name(db: Session, user: User) -> None:
    bank = bank_account(db, user)
    satispay = Account(
        user_id=user.id, name=None, type=AccountType.WALLET, feed=Feed.CSV, currency="EUR"
    )
    db.add(satispay)
    db.flush()

    results = push(
        db,
        user,
        RenameAccount(uuid7(), bank.id, "  Revolut CHF "),
        RenameAccount(uuid7(), satispay.id, "Satispay di casa"),
    )
    assert [r.outcome for r in results] == [Outcome.APPLIED, Outcome.APPLIED]
    assert (bank.name, satispay.name) == ("Revolut CHF", "Satispay di casa")

    push(db, user, RenameAccount(uuid7(), bank.id, "   "))
    assert bank.name is None


def test_an_account_i_do_not_have_is_not_renamed(db: Session, user: User) -> None:
    [result] = push(db, user, RenameAccount(uuid7(), uuid7(), "X"))

    assert result.rejection is Rejection.NOT_FOUND


def test_a_manual_current_account_is_refused(db: Session, user: User) -> None:
    [result] = push(db, user, UpsertAccount(uuid7(), uuid7(), "Conto", AccountType.CURRENT, False))

    assert result.rejection is Rejection.TYPE_NOT_MANUAL


def test_a_new_manual_account_needs_a_name(db: Session, user: User) -> None:
    [result] = push(db, user, UpsertAccount(uuid7(), uuid7(), "  ", AccountType.OTHER, False))

    assert result.rejection is Rejection.NAME_REQUIRED


# --- movements I type -------------------------------------------------------------------------


def test_a_typed_movement_is_born_seen_booked_and_manual(db: Session, user: User) -> None:
    mutation = typed(cash(db, user))

    [result] = push(db, user, mutation)

    assert result.outcome is Outcome.APPLIED
    assert result.splits_version is not None
    movement = db.get_one(Movement, mutation.movement_id)
    assert (movement.origin, movement.status, movement.review) == (
        Origin.MANUAL,
        MovementStatus.BOOKED,
        Review.SEEN,
    )
    assert (movement.date, movement.booking_date) == (DAY, DAY)
    assert movement.amount == movement.base_amount == Decimal("-5.00")
    [split] = live_splits(db, movement)
    assert (split.kind, split.classified_by) == (SplitKind.EXPENSE, ClassifiedBy.USER)


def test_editing_a_typed_movement_replaces_facts_and_splits(db: Session, user: User) -> None:
    account = cash(db, user)
    created = typed(account)
    [first] = push(db, user, created)
    assert first.splits_version is not None

    [result] = push(
        db,
        user,
        typed(account, "-7.50", movement_id=created.movement_id, base=first.splits_version),
    )

    assert result.outcome is Outcome.APPLIED
    movement = db.get_one(Movement, created.movement_id)
    assert movement.amount == Decimal("-7.50")
    assert [s.amount for s in live_splits(db, movement)] == [Decimal("-7.50")]


def test_sending_the_same_typed_movement_twice_is_harmless(db: Session, user: User) -> None:
    mutation = typed(cash(db, user))

    results = push(db, user, mutation, mutation)

    assert [r.outcome for r in results] == [Outcome.APPLIED, Outcome.APPLIED]


def test_an_edit_on_an_old_block_is_a_conflict(db: Session, user: User) -> None:
    account = cash(db, user)
    created = typed(account)
    push(db, user, created)

    [result] = push(db, user, typed(account, "-6", movement_id=created.movement_id, base=0))

    assert result.outcome is Outcome.CONFLICT


def test_splits_must_add_up_to_the_typed_amount(db: Session, user: User) -> None:
    account = cash(db, user)
    mutation = typed(account)
    wrong = UpsertManualMovement(
        mutation.id,
        mutation.movement_id,
        mutation.facts,
        0,
        (SplitDraft(uuid7(), Decimal("-4"), SplitKind.EXPENSE, ClassifiedBy.USER),),
    )

    [result] = push(db, user, wrong)

    assert result.rejection is Rejection.SPLITS_DO_NOT_ADD_UP
    assert db.get(Movement, mutation.movement_id) is None


def test_a_bank_movement_is_not_edited_as_a_typed_one(db: Session, user: User) -> None:
    account = bank_account(db, user)
    movement = from_bank(db, user, account)

    [edit, delete] = push(
        db,
        user,
        typed(account, movement_id=movement.id, base=movement.version),
        DeleteMovement(uuid7(), movement.id),
    )

    assert (edit.rejection, delete.rejection) == (Rejection.NOT_MANUAL, Rejection.NOT_MANUAL)


def test_a_typed_movement_can_be_deleted_with_its_splits(db: Session, user: User) -> None:
    created = typed(cash(db, user))
    push(db, user, created)

    [result] = push(db, user, DeleteMovement(uuid7(), created.movement_id))

    assert result.outcome is Outcome.APPLIED
    movement = db.get_one(Movement, created.movement_id)
    assert movement.deleted_at == NOW
    assert live_splits(db, movement) == []


def test_a_typed_movement_reaches_the_other_devices(db: Session, user: User) -> None:
    created = typed(cash(db, user))
    push(db, user, created)

    changes = pull_changes(db, user, since=0, limit=100)

    assert [m.id for m in changes.movements] == [created.movement_id]
    assert len(changes.splits[created.movement_id]) == 1


# --- counting the cash ------------------------------------------------------------------------


def test_a_counted_balance_is_stored_once(db: Session, user: User) -> None:
    account = cash(db, user)
    mutation = AddBalanceSnapshot(uuid7(), uuid7(), account.id, Decimal("42.50"), NOW)

    results = push(db, user, mutation, mutation)

    assert [r.outcome for r in results] == [Outcome.APPLIED, Outcome.APPLIED]
    snapshot = db.get_one(BalanceSnapshot, mutation.snapshot_id)
    assert (snapshot.amount, snapshot.currency, snapshot.observed_at) == (
        Decimal("42.50"),
        "EUR",
        NOW,
    )


def test_a_balance_is_not_counted_on_a_bank_account(db: Session, user: User) -> None:
    account = bank_account(db, user)

    [result] = push(db, user, AddBalanceSnapshot(uuid7(), uuid7(), account.id, Decimal(1), NOW))

    assert result.rejection is Rejection.NOT_MANUAL


# --- merging (case 4) -------------------------------------------------------------------------


def test_a_typed_coffee_takes_the_banks_facts_and_keeps_my_meaning(db: Session, user: User) -> None:
    account = bank_account(db, user)
    created = typed(account, kind=SplitKind.EXPENSE)
    push(db, user, created)
    bank = from_bank(db, user, account)
    survivor_id, merged_id = sorted([created.movement_id, bank.id], key=lambda i: i.int)
    assert survivor_id == created.movement_id  # typed first: smaller v7 id

    [result] = push(db, user, MergeMovements(uuid7(), survivor_id, merged_id))

    assert result.outcome is Outcome.APPLIED
    survivor = db.get_one(Movement, survivor_id)
    assert survivor.source_record_id is not None
    assert (survivor.counterparty, survivor.date) == ("BAR MARIO SRL", DAY + dt.timedelta(days=1))
    assert survivor.origin is Origin.MANUAL  # how it was born never changes
    assert survivor.manual_facts is not None
    assert survivor.manual_facts["counterparty"] == "Bar"
    [split] = live_splits(db, survivor)
    assert (split.kind, split.classified_by) == (SplitKind.EXPENSE, ClassifiedBy.USER)
    assert (bank.merged_into, bank.deleted_at, bank.source_record_id) == (survivor_id, NOW, None)
    assert live_splits(db, bank) == []


def test_merging_twice_is_harmless(db: Session, user: User) -> None:
    account = bank_account(db, user)
    created = typed(account)
    push(db, user, created)
    bank = from_bank(db, user, account)
    merge = MergeMovements(uuid7(), created.movement_id, bank.id)

    results = push(db, user, merge, merge)

    assert [r.outcome for r in results] == [Outcome.APPLIED, Outcome.APPLIED]


def test_the_bigger_id_never_survives(db: Session, user: User) -> None:
    account = bank_account(db, user)
    created = typed(account)
    push(db, user, created)
    bank = from_bank(db, user, account)

    [result] = push(db, user, MergeMovements(uuid7(), bank.id, created.movement_id))

    assert result.rejection is Rejection.NOT_MERGEABLE


def test_two_bank_movements_are_never_merged(db: Session, user: User) -> None:
    account = bank_account(db, user)
    first, second = from_bank(db, user, account), from_bank(db, user, account)

    [result] = push(db, user, MergeMovements(uuid7(), first.id, second.id))

    assert result.rejection is Rejection.NOT_MERGEABLE


def test_movements_on_different_accounts_are_not_merged(db: Session, user: User) -> None:
    created = typed(cash(db, user))
    push(db, user, created)
    bank = from_bank(db, user, bank_account(db, user))

    [result] = push(db, user, MergeMovements(uuid7(), created.movement_id, bank.id))

    assert result.rejection is Rejection.NOT_MERGEABLE


def test_after_a_merge_the_typed_movement_is_the_banks_and_cannot_be_edited(
    db: Session, user: User
) -> None:
    account = bank_account(db, user)
    created = typed(account)
    [first] = push(db, user, created)
    bank = from_bank(db, user, account)
    push(db, user, MergeMovements(uuid7(), created.movement_id, bank.id))
    assert first.splits_version is not None

    [result] = push(
        db, user, typed(account, movement_id=created.movement_id, base=first.splits_version)
    )

    assert result.rejection is Rejection.NOT_MANUAL


def test_one_typed_and_deleted_before_the_first_sync_is_created_then_deleted(
    db: Session, user: User
) -> None:
    create = typed(cash(db, user))

    results = push(db, user, create, DeleteMovement(uuid7(), create.movement_id))

    assert [r.outcome for r in results] == [Outcome.APPLIED, Outcome.APPLIED]
    movement = db.get(Movement, create.movement_id)
    assert movement is not None
    assert movement.deleted_at == NOW
    assert live_splits(db, movement) == []
