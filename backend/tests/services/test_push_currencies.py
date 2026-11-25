"""Manual accounts in a foreign currency (Valute estere, part 2): the account's currency is fixed
when it is created, and the server gives every typed movement its value in the base currency
with the ECB rate of its payment date."""

import datetime as dt
from dataclasses import replace
from decimal import Decimal
from uuid import uuid7

import pytest
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from spiccioli.db.models import Account, ExchangeRate, Movement, User
from spiccioli.domain.account import AccountType
from spiccioli.domain.movement import SplitKind
from spiccioli.services.mutations import (
    LinkTransfer,
    MergeMovements,
    Outcome,
    Rejection,
    ReplaceSplits,
    UnlinkTransfer,
    UpsertAccount,
)
from tests.services.test_push import push
from tests.services.test_push_manual import DAY, bank_account, cash, from_bank, typed
from tests.services.test_push_transfers import half, withdrawal
from tests.services.test_push_unmerge import mine, unclassified, unmerge, version


def usd_rates(db: Session, rates: dict[dt.date, str]) -> None:
    db.add_all(ExchangeRate(date=d, currency="USD", per_eur=Decimal(r)) for d, r in rates.items())
    db.flush()


def usd_cash(db: Session, user: User) -> Account:
    usd_rates(db, {DAY - dt.timedelta(days=1): "1.10"})
    mutation = UpsertAccount(uuid7(), uuid7(), "Dollari", AccountType.CASH, False, currency="USD")
    [result] = push(db, user, mutation)
    assert result.outcome is Outcome.APPLIED
    return db.get_one(Account, mutation.account_id)


def usd_pocket(db: Session, user: User) -> Account:
    account = bank_account(db, user)
    account.currency = "USD"
    return account


def usd_bank_movement(
    db: Session, user: User, amount: str, account: Account | None = None
) -> Movement:
    """A row on a dollar pocket of the bank, worth 1/1.10 of it in euros."""
    movement = from_bank(db, user, account or usd_pocket(db, user), amount)
    movement.currency = "USD"
    movement.base_amount = (Decimal(amount) / Decimal("1.10")).quantize(Decimal("0.01"))
    for split in movement.splits:
        split.currency = "USD"
    db.flush()
    return movement


# --- the account ------------------------------------------------------------------------------


def test_a_manual_account_can_be_in_a_currency_the_ecb_publishes(db: Session, user: User) -> None:
    account = usd_cash(db, user)

    assert (account.currency, account.type) == ("USD", AccountType.CASH)


def test_a_currency_without_rates_is_refused(db: Session, user: User) -> None:
    mutation = UpsertAccount(uuid7(), uuid7(), "Oro", AccountType.OTHER, False, currency="XAU")

    [result] = push(db, user, mutation)

    assert result.rejection is Rejection.UNSUPPORTED_CURRENCY
    assert db.get(Account, mutation.account_id) is None


def test_an_account_keeps_its_currency(db: Session, user: User) -> None:
    account = usd_cash(db, user)
    rename = UpsertAccount(uuid7(), account.id, "Contanti USA", AccountType.CASH, False)

    [changed] = push(db, user, replace(rename, id=uuid7(), currency="EUR"))
    [same] = push(db, user, replace(rename, id=uuid7(), currency="USD"))
    [left_out] = push(db, user, rename)

    assert changed.rejection is Rejection.CURRENCY_CHANGED
    assert same.outcome is left_out.outcome is Outcome.APPLIED
    assert (account.name, account.currency) == ("Contanti USA", "USD")


# --- movements I type -------------------------------------------------------------------------


def test_a_typed_movement_is_worth_the_rate_of_its_day(db: Session, user: User) -> None:
    mutation = typed(usd_cash(db, user), "-11.00")

    [result] = push(db, user, mutation)

    assert result.outcome is Outcome.APPLIED
    movement = db.get_one(Movement, mutation.movement_id)
    assert (movement.amount, movement.currency) == (Decimal("-11.00"), "USD")
    assert movement.base_amount == Decimal("-10.00")


def test_the_value_stays_until_amount_or_date_change(db: Session, user: User) -> None:
    created = typed(usd_cash(db, user), "-11.00")
    push(db, user, created)
    usd_rates(db, {DAY: "1.25"})  # published after I typed it
    movement = db.get_one(Movement, created.movement_id)

    described = replace(created, id=uuid7(), facts=replace(created.facts, description="Taxi"))
    push(db, user, replace(described, base_splits_version=version(db, movement.id)))
    assert movement.base_amount == Decimal("-10.00")

    next_day = DAY + dt.timedelta(days=1)
    moved = replace(created, id=uuid7(), facts=replace(created.facts, date=next_day))
    push(db, user, replace(moved, base_splits_version=version(db, movement.id)))
    assert movement.base_amount == Decimal("-8.80")


def test_without_a_rate_the_movement_is_refused(db: Session, user: User) -> None:
    account = usd_cash(db, user)
    mutation = typed(account, "-11.00", date=DAY - dt.timedelta(days=30))

    [result] = push(db, user, mutation)

    assert result.rejection is Rejection.MISSING_RATE
    assert db.get(Movement, mutation.movement_id) is None


def test_a_euro_account_still_needs_no_rate(db: Session, user: User) -> None:
    mutation = typed(cash(db, user), "-5.00")

    push(db, user, mutation)

    assert db.get_one(Movement, mutation.movement_id).base_amount == Decimal("-5.00")


def test_unmerging_gives_back_the_value_i_had(db: Session, user: User) -> None:
    usd_rates(db, {DAY - dt.timedelta(days=1): "1.10"})
    account = usd_pocket(db, user)
    created = typed(account, "-11.00")
    push(db, user, created)
    bank = usd_bank_movement(db, user, "-12.10", account)
    survivor = db.get_one(Movement, created.movement_id)
    push(db, user, MergeMovements(uuid7(), survivor.id, bank.id))
    assert survivor.base_amount == Decimal("-11.00")  # the bank's -12.10 USD

    split_id = created.splits[0].id
    [result] = push(
        db,
        user,
        unmerge(db, user, survivor, bank, (mine("-11.00", split_id),), (unclassified("-12.10"),)),
    )

    assert result.outcome is Outcome.APPLIED
    assert (survivor.amount, survivor.base_amount) == (Decimal("-11.00"), Decimal("-10.00"))
    assert bank.base_amount == Decimal("-11.00")


# --- transfers in one foreign currency --------------------------------------------------------


def test_the_generated_half_mirrors_the_value_of_the_transfer(db: Session, user: User) -> None:
    wallet = usd_cash(db, user)
    atm = usd_bank_movement(db, user, "-110.00")  # worth -100.00 €
    splits, _ = withdrawal(atm, wallet, fee="-11.00", transfer="-99.00")
    generated = half(atm, wallet, "99.00")

    results = push(db, user, splits, generated)

    assert [r.outcome for r in results] == [Outcome.APPLIED, Outcome.APPLIED]
    other = db.get_one(Movement, generated.movement_id)
    assert (other.amount, other.currency, other.base_amount) == (
        Decimal("99.00"),
        "USD",
        Decimal("90.00"),
    )


# --- transfers between two currencies (part 3a) -----------------------------------------------


def abroad(atm: Movement, to: Account, arrived: str | None) -> ReplaceSplits:
    """The 202 € withdrawal, 200 € of it moved to `to` where `arrived` came out of the ATM."""
    splits, moved = withdrawal(atm, to)
    said = replace(moved, transfer_amount=Decimal(arrived) if arrived else None)
    return replace(splits, splits=(said, *splits.splits[1:]))


def test_a_transfer_between_currencies_generates_what_arrived(db: Session, user: User) -> None:
    wallet = usd_cash(db, user)
    atm = from_bank(db, user, bank_account(db, user), "-202.00")  # in euros
    generated = half(atm, wallet, "216.20")

    results = push(db, user, abroad(atm, wallet, "216.20"), generated)

    assert [r.outcome for r in results] == [Outcome.APPLIED, Outcome.APPLIED]
    other = db.get_one(Movement, generated.movement_id)
    # Worth what left the bank, not the ECB's 196.55 €: the exchange cost what it cost.
    assert (other.amount, other.currency, other.base_amount) == (
        Decimal("216.20"),
        "USD",
        Decimal("200.00"),
    )
    [moved] = [s for s in atm.splits if s.transfer_account_id == wallet.id]
    assert moved.transfer_amount == Decimal("216.20")


def test_without_what_arrived_no_half_is_generated(db: Session, user: User) -> None:
    wallet = usd_cash(db, user)
    atm = from_bank(db, user, bank_account(db, user), "-202.00")

    [splits, result] = push(db, user, abroad(atm, wallet, None), half(atm, wallet))

    assert splits.outcome is Outcome.APPLIED  # the cash just does not move yet
    assert result.rejection is Rejection.NO_TRANSFER_SPLIT


def test_a_half_that_is_not_what_arrived_is_refused(db: Session, user: User) -> None:
    wallet = usd_cash(db, user)
    atm = from_bank(db, user, bank_account(db, user), "-202.00")

    [_, result] = push(db, user, abroad(atm, wallet, "216.20"), half(atm, wallet, "200.00"))

    assert result.rejection is Rejection.NO_TRANSFER_SPLIT


def test_what_arrived_goes_the_other_way(db: Session, user: User) -> None:
    wallet = usd_cash(db, user)
    atm = from_bank(db, user, bank_account(db, user), "-202.00")

    [result] = push(db, user, abroad(atm, wallet, "-216.20"))

    assert result.rejection is Rejection.BAD_TRANSFER_AMOUNT


def test_in_the_same_currency_nothing_else_arrives(db: Session, user: User) -> None:
    wallet = cash(db, user)  # in euros, like the bank
    atm = from_bank(db, user, bank_account(db, user), "-202.00")

    [result] = push(db, user, abroad(atm, wallet, "200.00"))

    assert result.rejection is Rejection.BAD_TRANSFER_AMOUNT


def test_toward_a_bank_account_the_other_half_says_what_arrived(db: Session, user: User) -> None:
    atm = from_bank(db, user, bank_account(db, user), "-202.00")

    [result] = push(db, user, abroad(atm, usd_pocket(db, user), "216.20"))

    assert result.rejection is Rejection.BAD_TRANSFER_AMOUNT


def test_the_half_follows_the_value_when_the_bank_changes_it(db: Session, user: User) -> None:
    wallet = usd_cash(db, user)
    atm = from_bank(db, user, bank_account(db, user), "-202.00")
    generated = half(atm, wallet, "216.20")
    push(db, user, abroad(atm, wallet, "216.20"), generated)
    atm.base_amount = Decimal("-204.02")  # e.g. the bank settled it at another value
    db.flush()

    [result] = push(db, user, replace(generated, id=uuid7(), base_splits_version=1))

    assert result.outcome is Outcome.APPLIED
    assert db.get_one(Movement, generated.movement_id).base_amount == Decimal("202.00")


def test_only_a_transfer_with_its_account_keeps_what_arrived(db: Session, user: User) -> None:
    atm = from_bank(db, user, bank_account(db, user), "-5.00")
    [split] = atm.splits
    split.kind = SplitKind.EXPENSE
    split.transfer_amount = Decimal("5.40")

    with pytest.raises(IntegrityError, match="transfer_amount_only_on_transfer"):
        db.flush()


# --- two halves the bank reports in two currencies (part 3a) ----------------------------------


def top_up_in_dollars(db: Session, user: User) -> tuple[Movement, Movement]:
    """100 € out of the euro account, 108.10 $ into the dollar pocket (98.27 € at the ECB's)."""
    usd_rates(db, {DAY - dt.timedelta(days=1): "1.10"})
    out = from_bank(db, user, bank_account(db, user), "-100.00")
    into = usd_bank_movement(db, user, "108.10")
    return out, into


def test_linked_the_dollars_are_worth_the_euros_that_left(db: Session, user: User) -> None:
    out, into = top_up_in_dollars(db, user)

    [result] = push(db, user, LinkTransfer(uuid7(), out.id, into.id))

    assert result.outcome is Outcome.APPLIED
    assert (out.base_amount, into.base_amount) == (Decimal("-100.00"), Decimal("100.00"))


def test_unlinked_the_dollars_are_worth_the_ecb_rate_again(db: Session, user: User) -> None:
    out, into = top_up_in_dollars(db, user)
    push(db, user, LinkTransfer(uuid7(), out.id, into.id))

    [result] = push(db, user, UnlinkTransfer(uuid7(), out.id, into.id))

    assert result.outcome is Outcome.APPLIED
    assert (out.base_amount, into.base_amount) == (Decimal("-100.00"), Decimal("98.27"))


def test_linked_in_one_currency_each_keeps_its_value(db: Session, user: User) -> None:
    out = usd_bank_movement(db, user, "-110.00")  # -100.00 €
    into = usd_bank_movement(db, user, "110.00", bank_account(db, user))
    into.base_amount = Decimal("99.10")  # another day's rate
    db.flush()

    push(db, user, LinkTransfer(uuid7(), out.id, into.id))

    assert into.base_amount == Decimal("99.10")
