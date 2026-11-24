"""Manual accounts in a foreign currency (Valute estere, part 2): the account's currency is fixed
when it is created, and the server gives every typed movement its value in the base currency
with the ECB rate of its payment date."""

import datetime as dt
from dataclasses import replace
from decimal import Decimal
from uuid import uuid7

from sqlalchemy.orm import Session

from spiccioli.db.models import Account, ExchangeRate, Movement, User
from spiccioli.domain.account import AccountType
from spiccioli.services.mutations import (
    MergeMovements,
    Outcome,
    Rejection,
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


def test_a_transfer_between_currencies_is_not_generated_yet(db: Session, user: User) -> None:
    wallet = usd_cash(db, user)
    atm = from_bank(db, user, bank_account(db, user), "-202.00")  # in euros
    splits, _ = withdrawal(atm, wallet)
    generated = half(atm, wallet)

    [_, result] = push(db, user, splits, generated)

    assert result.rejection is Rejection.UNSUPPORTED_CURRENCY
