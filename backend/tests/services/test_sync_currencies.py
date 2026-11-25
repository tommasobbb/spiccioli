"""Bank accounts in a foreign currency: each movement is worth something in the base currency,
fixed when it is born with the rate of its day."""

import datetime as dt
from dataclasses import replace
from decimal import Decimal
from uuid import uuid7

from sqlalchemy import select
from sqlalchemy.orm import Session

from spiccioli.crypto import Cipher
from spiccioli.db.models import BalanceSnapshot, Connection, ExchangeRate, Movement, User
from spiccioli.domain.account import BalanceType
from spiccioli.domain.money import Money
from spiccioli.domain.sync_policy import SyncOutcome, SyncTrigger
from spiccioli.providers.base import ProviderBalance
from spiccioli.providers.fake import FAKE_ACCOUNT, FakeProvider, sample_row
from spiccioli.services.mutations import LinkTransfer
from spiccioli.services.sync import sync_connection
from tests.conftest import NOW
from tests.services.test_push import push
from tests.services.test_sync import TODAY, YESTERDAY, connect, live_movements

CHF_POCKET = replace(FAKE_ACCOUNT, uid="uid-chf", identification_hash="hash-chf", currency="CHF")


def store_chf_rates(db: Session, rates: dict[dt.date, str]) -> None:
    db.add_all(ExchangeRate(date=d, currency="CHF", per_eur=Decimal(r)) for d, r in rates.items())
    db.flush()


def every_day(first: dt.date, last: dt.date, rate: str) -> dict[dt.date, str]:
    return {first + dt.timedelta(days=n): rate for n in range((last - first).days + 1)}


def chf_provider(*rows: dict[str, object]) -> FakeProvider:
    provider = FakeProvider(accounts=[FAKE_ACCOUNT, CHF_POCKET], now=lambda: NOW)
    provider.transactions[FAKE_ACCOUNT.uid] = [sample_row("eur-1", "3.00", YESTERDAY, "Bar")]
    provider.transactions[CHF_POCKET.uid] = list(rows)
    provider.balances[CHF_POCKET.uid] = [
        ProviderBalance(amount=Money(Decimal("120.00"), "CHF"), balance_type=BalanceType.BOOKED)
    ]
    return provider


def chf_movements(db: Session) -> list[Movement]:
    return [m for m in live_movements(db) if m.currency == "CHF"]


def sync_at(db: Session, provider: FakeProvider, cipher: Cipher, at: dt.datetime) -> SyncOutcome:
    run = sync_connection(
        db,
        provider,
        cipher,
        db.scalars(select(Connection)).one(),
        SyncTrigger.MANUAL,
        now=at,
        initial_history_days=30,
    )
    db.flush()
    return run.outcome


def test_a_foreign_movement_keeps_its_amount_and_gets_a_base_value(
    db: Session, cipher: Cipher, user: User
) -> None:
    store_chf_rates(db, every_day(TODAY - dt.timedelta(days=10), TODAY, "0.94"))

    connect(
        db,
        chf_provider(sample_row("chf-1", "47.00", YESTERDAY, "Coop", currency="CHF")),
        cipher,
        user,
    )

    [movement] = chf_movements(db)
    assert (movement.amount, movement.currency) == (Decimal("-47.00"), "CHF")
    assert movement.base_amount == Decimal("-50.00")
    assert movement.splits[0].amount == Decimal("-47.00")  # splits stay in the account currency
    snapshot = db.scalars(select(BalanceSnapshot).where(BalanceSnapshot.currency == "CHF")).one()
    assert snapshot.amount == Decimal("120.00")  # balances keep their currency


def test_without_a_rate_the_account_waits_and_then_gets_its_whole_history(
    db: Session, cipher: Cipher, user: User
) -> None:
    six_days_ago = TODAY - dt.timedelta(days=6)
    provider = chf_provider(sample_row("chf-1", "9.40", six_days_ago, "Migros", currency="CHF"))

    connect(db, provider, cipher, user)  # no rates at all: the ECB was down
    assert sync_at(db, provider, cipher, NOW + dt.timedelta(days=3)) is SyncOutcome.SUCCESS

    assert chf_movements(db) == []
    assert len(live_movements(db)) == 1  # the euro account did not wait
    assert db.scalars(select(BalanceSnapshot).where(BalanceSnapshot.currency == "CHF")).all() == []

    store_chf_rates(db, every_day(TODAY - dt.timedelta(days=10), TODAY, "0.94"))
    sync_at(db, provider, cipher, NOW + dt.timedelta(days=4))

    # The connection now reads from 3 days ago; the pocket reads its initial history.
    [movement] = chf_movements(db)
    assert movement.base_amount == Decimal("-10.00")


def test_a_rewritten_row_keeps_the_value_it_was_born_with(
    db: Session, cipher: Cipher, user: User
) -> None:
    store_chf_rates(db, {YESTERDAY: "0.80", TODAY: "1.00"})
    provider = chf_provider(
        sample_row("chf-1", "20.00", YESTERDAY, "Hotel", status="PDNG", currency="CHF")
    )
    connect(db, provider, cipher, user)
    provider.transactions[CHF_POCKET.uid] = [
        sample_row("chf-1", "20.00", TODAY, "Hotel Zurich", status="PDNG", currency="CHF")
    ]

    sync_at(db, provider, cipher, NOW + dt.timedelta(hours=1))

    [movement] = chf_movements(db)
    assert (movement.date, movement.base_amount) == (TODAY, Decimal("-25.00"))  # 20 / 0.80


def test_a_new_amount_takes_the_rate_of_the_rows_day(
    db: Session, cipher: Cipher, user: User
) -> None:
    store_chf_rates(db, {YESTERDAY: "0.80", TODAY: "1.00"})
    provider = chf_provider(
        sample_row("chf-1", "20.00", YESTERDAY, "Hotel", status="PDNG", currency="CHF")
    )
    connect(db, provider, cipher, user)
    provider.transactions[CHF_POCKET.uid] = [
        sample_row("chf-1", "23.00", TODAY, "Hotel Zurich", currency="CHF")
    ]

    sync_at(db, provider, cipher, NOW + dt.timedelta(hours=1))

    [movement] = chf_movements(db)
    assert movement.base_amount == Decimal("-23.00")  # 23 / 1.00, today's row


def test_a_card_payment_abroad_keeps_its_original_amount(
    db: Session, provider: FakeProvider, cipher: Cipher, user: User
) -> None:
    row = sample_row("eur-9", "11.40", YESTERDAY, "Bookshop NYC")
    row["exchange_rate"] = {"instructed_amount": {"currency": "USD", "amount": "12.50"}}
    provider.transactions[FAKE_ACCOUNT.uid] = [row]

    connect(db, provider, cipher, user)

    [movement] = live_movements(db)
    assert (movement.amount, movement.base_amount) == (Decimal("-11.40"), Decimal("-11.40"))
    assert (movement.original_amount, movement.original_currency) == (Decimal("-12.50"), "USD")


def test_a_linked_half_keeps_what_it_cost_when_the_bank_changes_it(
    db: Session, cipher: Cipher, user: User
) -> None:
    # 100 € from the euro account to the franc pocket, both pending, linked by a "yes".
    store_chf_rates(db, every_day(TODAY - dt.timedelta(days=10), TODAY, "0.94"))
    provider = chf_provider(
        sample_row(
            "chf-in", "95.00", YESTERDAY, "Top-up", credit=True, status="PDNG", currency="CHF"
        )
    )
    provider.transactions[FAKE_ACCOUNT.uid] = [
        sample_row("eur-out", "100.00", YESTERDAY, "To Revolut", status="PDNG")
    ]
    connect(db, provider, cipher, user)
    [into] = chf_movements(db)
    [out] = [m for m in live_movements(db) if m.currency == "EUR"]
    push(db, user, LinkTransfer(uuid7(), out.id, into.id))
    # Both settle at other amounts: 96 francs (102.13 € at the ECB's) for 101 €.
    provider.transactions[CHF_POCKET.uid] = [
        sample_row("chf-in", "96.00", TODAY, "Top-up", credit=True, currency="CHF")
    ]
    provider.transactions[FAKE_ACCOUNT.uid] = [sample_row("eur-out", "101.00", TODAY, "To Revolut")]

    sync_at(db, provider, cipher, NOW + dt.timedelta(hours=1))

    assert (out.base_amount, into.amount, into.base_amount) == (
        Decimal("-101.00"),
        Decimal("96.00"),
        Decimal("101.00"),
    )
