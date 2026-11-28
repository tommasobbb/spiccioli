"""Bank sync end to end on Postgres, with the fake provider replaying what banks do."""

import datetime as dt
from dataclasses import replace
from decimal import Decimal

import pytest
from sqlalchemy import select
from sqlalchemy.orm import Session

from spiccioli.crypto import Cipher
from spiccioli.db.models import Account, BalanceSnapshot, Connection, Movement, SourceRecord, User
from spiccioli.domain.account import BalanceType, ConnectionStatus
from spiccioli.domain.money import Money
from spiccioli.domain.movement import ClassifiedBy, MovementStatus, Review
from spiccioli.domain.sync_policy import SyncBlock, SyncOutcome, SyncTrigger
from spiccioli.providers.base import ProviderBalance, PsuContext
from spiccioli.providers.fake import FAKE_ACCOUNT, FakeProvider, sample_row
from spiccioli.services.connections import (
    complete_connection,
    list_connections,
    start_connection,
)
from spiccioli.services.sync import sync_connection
from tests.conftest import NOW

UID = FAKE_ACCOUNT.uid
PSU = PsuContext(ip="203.0.113.7", user_agent="Spiccioli/1.0 iOS")
TODAY = NOW.date()
YESTERDAY = TODAY - dt.timedelta(days=1)


def connect(db: Session, provider: FakeProvider, cipher: Cipher, user: User) -> Connection:
    start = start_connection(db, provider, user, institution="Fake Bank", country="it", now=NOW)
    connection = db.get_one(Connection, start.connection_id)
    assert connection.auth_state is not None
    complete_connection(
        db,
        provider,
        cipher,
        state=connection.auth_state,
        code="ok",
        error=None,
        now=NOW,
        initial_history_days=7,
    )
    db.flush()
    return connection


def connect_another_bank(
    db: Session, provider: FakeProvider, cipher: Cipher, user: User
) -> Connection:
    """A second connection with its own account, so it does not take over the first one."""
    accounts = provider.accounts
    provider.accounts = [replace(FAKE_ACCOUNT, uid="other-uid", identification_hash="other")]
    try:
        return connect(db, provider, cipher, user)
    finally:
        provider.accounts = accounts


def sync(
    db: Session,
    provider: FakeProvider,
    cipher: Cipher,
    connection: Connection,
    *,
    at: dt.datetime,
    trigger: SyncTrigger = SyncTrigger.MANUAL,
    psu: PsuContext | None = None,
) -> tuple[SyncOutcome, int, int, int]:
    run = sync_connection(
        db, provider, cipher, connection, trigger, now=at, initial_history_days=7, psu=psu
    )
    db.flush()
    return run.outcome, run.new_movements, run.updated_movements, run.removed_movements


def live_movements(db: Session) -> list[Movement]:
    return list(
        db.scalars(select(Movement).where(Movement.deleted_at.is_(None)).order_by(Movement.date))
    )


def test_connecting_imports_recent_movements_with_a_neutral_split(
    db: Session, provider: FakeProvider, cipher: Cipher, user: User
) -> None:
    provider.transactions[UID] = [
        sample_row("r1", "5.00", YESTERDAY, "Bar Centrale"),
        sample_row("r2", "40.00", TODAY - dt.timedelta(days=30), "Too old"),
    ]

    connect(db, provider, cipher, user)

    [movement] = live_movements(db)
    assert movement.amount == Decimal("-5.00")
    assert movement.status is MovementStatus.BOOKED
    assert movement.review is Review.NEW
    [split] = movement.splits
    assert split.amount == movement.amount
    assert split.kind is None
    assert split.classified_by is ClassifiedBy.AUTO


def test_session_id_is_stored_encrypted(
    db: Session, provider: FakeProvider, cipher: Cipher, user: User
) -> None:
    connection = connect(db, provider, cipher, user)

    assert connection.status is ConnectionStatus.ACTIVE
    assert connection.encrypted_session is not None
    assert "fake-session" not in connection.encrypted_session
    assert cipher.decrypt(connection.encrypted_session).startswith("fake-session")


def test_resync_creates_no_duplicates(
    db: Session, provider: FakeProvider, cipher: Cipher, user: User
) -> None:
    provider.transactions[UID] = [
        sample_row("r1", "5.00", YESTERDAY, "Bar"),
        sample_row(None, "1.20", YESTERDAY, "Caffe"),
        sample_row(None, "1.20", YESTERDAY, "Caffe"),
    ]
    connection = connect(db, provider, cipher, user)

    outcome, new, updated, removed = sync(
        db, provider, cipher, connection, at=NOW + dt.timedelta(hours=1)
    )

    assert (outcome, new, updated, removed) == (SyncOutcome.SUCCESS, 0, 0, 0)
    assert len(live_movements(db)) == 3  # two identical coffees are two movements


def test_enriched_description_with_the_same_entry_reference_is_not_a_duplicate(
    db: Session, provider: FakeProvider, cipher: Cipher, user: User
) -> None:
    provider.transactions[UID] = [sample_row("r1", "32.10", YESTERDAY, "POS 1234 ESSELUNGA MI")]
    connection = connect(db, provider, cipher, user)
    provider.transactions[UID] = [sample_row("r1", "32.10", YESTERDAY, "Esselunga Milano")]

    sync(db, provider, cipher, connection, at=NOW + dt.timedelta(hours=1))

    [movement] = live_movements(db)
    assert movement.description == "POS 1234 ESSELUNGA MI"  # booked facts are never rewritten


def test_pending_settles_into_the_same_movement_with_the_same_reference(
    db: Session, provider: FakeProvider, cipher: Cipher, user: User
) -> None:
    provider.transactions[UID] = [sample_row("r1", "20.00", YESTERDAY, "Hotel", status="PDNG")]
    connection = connect(db, provider, cipher, user)
    [pending] = live_movements(db)
    provider.transactions[UID] = [sample_row("r1", "23.50", YESTERDAY, "Hotel Roma")]

    _, new, updated, _ = sync(db, provider, cipher, connection, at=NOW + dt.timedelta(hours=1))

    [booked] = live_movements(db)
    assert (new, updated) == (0, 1)
    assert booked.id == pending.id
    assert booked.status is MovementStatus.BOOKED
    assert booked.amount == Decimal("-23.50")
    assert booked.booking_date == YESTERDAY


def test_pending_settles_into_the_same_movement_when_the_key_changes(
    db: Session, provider: FakeProvider, cipher: Cipher, user: User
) -> None:
    provider.transactions[UID] = [sample_row(None, "9.90", YESTERDAY, "Amazon", status="PDNG")]
    connection = connect(db, provider, cipher, user)
    [pending] = live_movements(db)
    provider.transactions[UID] = [sample_row("booked-77", "9.90", TODAY, "AMAZON EU SARL")]

    _, new, updated, _ = sync(db, provider, cipher, connection, at=NOW + dt.timedelta(hours=1))

    [booked] = live_movements(db)
    assert (new, updated) == (0, 1)
    assert booked.id == pending.id
    assert booked.status is MovementStatus.BOOKED
    record = db.get_one(SourceRecord, booked.source_record_id)
    assert record.entry_reference == "booked-77"


def test_a_hold_the_bank_stops_sending_is_removed_after_a_few_days(
    db: Session, provider: FakeProvider, cipher: Cipher, user: User
) -> None:
    provider.transactions[UID] = [sample_row("hold", "50.00", TODAY, "Benzina", status="PDNG")]
    connection = connect(db, provider, cipher, user)
    provider.transactions[UID] = []

    sync(db, provider, cipher, connection, at=NOW + dt.timedelta(days=1))
    assert len(live_movements(db)) == 1  # a late bank is not a cancelled payment

    *_, removed = sync(db, provider, cipher, connection, at=NOW + dt.timedelta(days=5))
    assert removed == 1
    assert live_movements(db) == []


def test_rejected_row_removes_its_pending_movement(
    db: Session, provider: FakeProvider, cipher: Cipher, user: User
) -> None:
    provider.transactions[UID] = [sample_row("r1", "15.00", TODAY, "Taxi", status="PDNG")]
    connection = connect(db, provider, cipher, user)
    provider.transactions[UID] = [sample_row("r1", "15.00", TODAY, "Taxi", status="RJCT")]

    *_, removed = sync(db, provider, cipher, connection, at=NOW + dt.timedelta(hours=1))

    assert removed == 1
    assert live_movements(db) == []


def test_balances_are_saved_as_snapshots(
    db: Session, provider: FakeProvider, cipher: Cipher, user: User
) -> None:
    provider.balances[UID] = [ProviderBalance(Money.parse("1234.56", "EUR"), BalanceType.BOOKED)]

    connect(db, provider, cipher, user)

    [snapshot] = db.scalars(select(BalanceSnapshot))
    assert snapshot.amount == Decimal("1234.56")
    assert snapshot.observed_at == NOW


def test_daily_limit_counts_manual_syncs_without_the_user_and_blocks_without_calling_the_bank(
    db: Session, provider: FakeProvider, cipher: Cipher, user: User
) -> None:
    connection = connect(db, provider, cipher, user)  # fetch 1
    for minutes in (10, 20, 30):  # fetches 2-4
        sync(db, provider, cipher, connection, at=NOW + dt.timedelta(minutes=minutes))
    calls_before = provider.fetch_count

    run = sync_connection(
        db,
        provider,
        cipher,
        connection,
        SyncTrigger.MANUAL,
        now=NOW + dt.timedelta(minutes=40),
        initial_history_days=7,
    )

    assert run.outcome is SyncOutcome.BLOCKED
    assert run.block is SyncBlock.DAILY_LIMIT_REACHED
    assert provider.fetch_count == calls_before


def test_expired_session_marks_the_connection_as_revoked(
    db: Session, provider: FakeProvider, cipher: Cipher, user: User
) -> None:
    connection = connect(db, provider, cipher, user)
    provider.session_valid = False

    outcome, *_ = sync(db, provider, cipher, connection, at=NOW + dt.timedelta(hours=1))

    assert outcome is SyncOutcome.FAILED
    assert connection.status is ConnectionStatus.REVOKED


def test_renewing_consent_keeps_the_same_accounts(
    db: Session, provider: FakeProvider, cipher: Cipher, user: User
) -> None:
    connect(db, provider, cipher, user)
    connect(db, provider, cipher, user)

    assert len(list(db.scalars(select(Account)))) == 1


def test_bank_ids_have_no_length_limit(db: Session, cipher: Cipher, user: User) -> None:
    # Enable Banking's identification_hash is base64 JSON + "." + a hash: 133 characters for
    # the first real bank. Provider ids are opaque, with no documented maximum length.
    account = replace(FAKE_ACCOUNT, identification_hash="h" * 300)
    provider = FakeProvider(accounts=[account], now=lambda: NOW)
    provider.transactions[account.uid] = [sample_row("r" * 300, "3.20", TODAY, "Bar")]

    connect(db, provider, cipher, user)

    assert [a.identification_hash for a in db.scalars(select(Account))] == ["h" * 300]
    assert [r.entry_reference for r in db.scalars(select(SourceRecord))] == ["r" * 300]


def test_account_without_a_product_is_named_after_bank_and_other_currencies(
    db: Session, cipher: Cipher, user: User
) -> None:
    pockets = [
        replace(
            FAKE_ACCOUNT,
            uid=f"uid-{currency}",
            identification_hash=currency,
            product=None,
            currency=currency,
        )
        for currency in ("EUR", "CHF")
    ]

    connect(db, FakeProvider(accounts=pockets, now=lambda: NOW), cipher, user)

    assert sorted(a.name or "" for a in db.scalars(select(Account))) == [
        "Fake Bank",
        "Fake Bank CHF",
    ]


def test_starting_again_replaces_an_abandoned_attempt(
    db: Session, provider: FakeProvider, cipher: Cipher, user: User
) -> None:
    start_connection(db, provider, user, institution="Fake Bank", country="it", now=NOW)
    other = start_connection(db, provider, user, institution="Other Bank", country="it", now=NOW)

    connection = connect(db, provider, cipher, user)

    assert {c.id for c in list_connections(db, provider, user)} == {
        other.connection_id,
        connection.id,
    }


@pytest.mark.parametrize("hours_later", [1, 5])
def test_scheduled_sync_waits_six_hours(
    db: Session, provider: FakeProvider, cipher: Cipher, user: User, hours_later: int
) -> None:
    connection = connect(db, provider, cipher, user)

    outcome, *_ = sync(
        db,
        provider,
        cipher,
        connection,
        at=NOW + dt.timedelta(hours=hours_later),
        trigger=SyncTrigger.SCHEDULED,
    )

    assert outcome is SyncOutcome.BLOCKED


def use_the_daily_limit(
    db: Session, provider: FakeProvider, cipher: Cipher, user: User
) -> Connection:
    connection = connect(db, provider, cipher, user)  # fetch 1
    for minutes in (10, 20, 30):  # fetches 2-4
        sync(db, provider, cipher, connection, at=NOW + dt.timedelta(minutes=minutes))
    return connection


def test_connecting_and_scheduled_syncs_do_not_say_the_user_is_present(
    db: Session, provider: FakeProvider, cipher: Cipher, user: User
) -> None:
    connection = connect(db, provider, cipher, user)

    sync(
        db,
        provider,
        cipher,
        connection,
        at=NOW + dt.timedelta(hours=7),
        trigger=SyncTrigger.SCHEDULED,
    )

    assert provider.psu_seen == [None, None]


def test_pull_to_refresh_tells_the_bank_and_skips_the_daily_limit(
    db: Session, provider: FakeProvider, cipher: Cipher, user: User
) -> None:
    connection = use_the_daily_limit(db, provider, cipher, user)
    provider.transactions[UID] = [sample_row("late", "4.50", TODAY, "Bar")]

    run = sync_connection(
        db,
        provider,
        cipher,
        connection,
        SyncTrigger.MANUAL,
        now=NOW + dt.timedelta(minutes=40),
        initial_history_days=7,
        psu=PSU,
    )

    assert (run.outcome, run.new_movements, run.psu_present) == (SyncOutcome.SUCCESS, 1, True)
    assert provider.psu_seen[-1] == PSU


def test_user_present_fetches_leave_the_daily_limit_to_the_background(
    db: Session, provider: FakeProvider, cipher: Cipher, user: User
) -> None:
    connection = connect(db, provider, cipher, user)  # fetch 1 of 4
    for minutes in range(10, 60, 10):
        sync(db, provider, cipher, connection, at=NOW + dt.timedelta(minutes=minutes), psu=PSU)

    outcome, *_ = sync(
        db,
        provider,
        cipher,
        connection,
        at=NOW + dt.timedelta(hours=7),
        trigger=SyncTrigger.SCHEDULED,
    )

    assert outcome is SyncOutcome.SUCCESS


def test_pull_to_refresh_twice_in_a_minute_is_too_soon(
    db: Session, provider: FakeProvider, cipher: Cipher, user: User
) -> None:
    connection = connect(db, provider, cipher, user)
    sync(db, provider, cipher, connection, at=NOW + dt.timedelta(minutes=5), psu=PSU)
    calls_before = provider.fetch_count

    run = sync_connection(
        db,
        provider,
        cipher,
        connection,
        SyncTrigger.MANUAL,
        now=NOW + dt.timedelta(minutes=5, seconds=30),
        initial_history_days=7,
        psu=PSU,
    )

    assert (run.outcome, run.block) == (SyncOutcome.BLOCKED, SyncBlock.TOO_SOON)
    assert provider.fetch_count == calls_before


def test_refused_psu_headers_fetch_again_without_them_and_count(
    db: Session, provider: FakeProvider, cipher: Cipher, user: User
) -> None:
    connection = connect(db, provider, cipher, user)  # fetch 1
    for minutes in (10, 20):  # fetches 2-3: one left
        sync(db, provider, cipher, connection, at=NOW + dt.timedelta(minutes=minutes))
    provider.refuse_psu = True
    provider.transactions[UID] = [sample_row("late", "4.50", TODAY, "Bar")]

    run = sync_connection(
        db,
        provider,
        cipher,
        connection,
        SyncTrigger.MANUAL,
        now=NOW + dt.timedelta(minutes=30),
        initial_history_days=7,
        psu=PSU,
    )

    assert (run.outcome, run.new_movements) == (SyncOutcome.SUCCESS, 1)
    assert (run.fetched, run.psu_present) == (True, False)
    assert provider.psu_seen[-2:] == [PSU, None]


def test_refused_psu_headers_respect_the_daily_limit(
    db: Session, provider: FakeProvider, cipher: Cipher, user: User
) -> None:
    connection = use_the_daily_limit(db, provider, cipher, user)
    provider.refuse_psu = True
    calls_before = provider.fetch_count

    run = sync_connection(
        db,
        provider,
        cipher,
        connection,
        SyncTrigger.MANUAL,
        now=NOW + dt.timedelta(minutes=40),
        initial_history_days=7,
        psu=PSU,
    )

    assert (run.outcome, run.block) == (SyncOutcome.BLOCKED, SyncBlock.DAILY_LIMIT_REACHED)
    assert (run.fetched, provider.fetch_count) == (False, calls_before)
