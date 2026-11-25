"""The background job: one transaction per connection, the policy decides who fetches."""

import datetime as dt
import logging
from typing import Any

import pytest
from cryptography.fernet import Fernet
from sqlalchemy import Engine, select
from sqlalchemy.orm import Session

from spiccioli.crypto import Cipher, MissingEncryptionKeyError
from spiccioli.db.models import Connection, SyncRun, User
from spiccioli.db.session import make_session_factory
from spiccioli.domain.account import ConnectionStatus
from spiccioli.domain.sync_policy import SyncBlock, SyncOutcome
from spiccioli.providers.fake import FakeProvider
from spiccioli.services import sync
from spiccioli.services.sync import sync_due_connections
from tests.conftest import NOW
from tests.services.test_sync import connect, connect_another_bank

DUE = NOW + dt.timedelta(hours=7)
BANK_DATA = "IT60X0542811101000000123456"


def test_sync_due_runs_only_connections_past_the_interval(
    db: Session, engine: Engine, provider: FakeProvider, cipher: Cipher, user: User
) -> None:
    connect(db, provider, cipher, user)
    db.commit()
    factory = make_session_factory(engine)

    too_soon = sync_due_connections(
        factory, provider, cipher, now=NOW + dt.timedelta(hours=2), initial_history_days=7
    )
    due = sync_due_connections(factory, provider, cipher, now=DUE, initial_history_days=7)

    assert [(r.outcome, r.block) for r in too_soon.runs] == [
        (SyncOutcome.BLOCKED, SyncBlock.TOO_SOON)
    ]
    assert [r.outcome for r in due.runs] == [SyncOutcome.SUCCESS]
    assert due.crashed == []


def test_a_session_encrypted_with_another_key_asks_for_a_new_consent(
    db: Session, engine: Engine, provider: FakeProvider, cipher: Cipher, user: User
) -> None:
    lost = connect(db, provider, cipher, user)
    lost.encrypted_session = Cipher(Fernet.generate_key().decode()).encrypt("old-session")
    healthy = connect_another_bank(db, provider, cipher, user)
    db.commit()

    report = sync_due_connections(
        make_session_factory(engine), provider, cipher, now=DUE, initial_history_days=7
    )

    by_connection = {r.connection_id: r for r in report.runs}
    assert by_connection[healthy.id].outcome is SyncOutcome.SUCCESS
    failed = by_connection[lost.id]
    assert (failed.outcome, failed.error) == (
        SyncOutcome.FAILED,
        "stored session cannot be decrypted",
    )
    assert failed.fetched is False  # the bank was never reached: no daily quota spent
    assert report.crashed == []  # an expected failure, not a bug
    db.expire_all()
    assert db.get_one(Connection, lost.id).status is ConnectionStatus.REVOKED
    assert db.get_one(Connection, healthy.id).status is ConnectionStatus.ACTIVE


def test_a_crashing_connection_is_rolled_back_and_the_others_still_sync(
    db: Session,
    engine: Engine,
    provider: FakeProvider,
    cipher: Cipher,
    user: User,
    caplog: pytest.LogCaptureFixture,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    broken = connect(db, provider, cipher, user)
    healthy = connect_another_bank(db, provider, cipher, user)
    db.commit()
    real_sync = sync.sync_connection

    def sync_with_a_bug(
        session: Session,
        provider: FakeProvider,
        cipher: Cipher,
        connection: Connection,
        *args: Any,
        **kwargs: Any,
    ) -> SyncRun:
        run = real_sync(session, provider, cipher, connection, *args, **kwargs)
        if connection.id == broken.id:  # crashes after writing: the writes must be undone
            raise RuntimeError(f"unexpected payload for {BANK_DATA}")
        return run

    monkeypatch.setattr(sync, "sync_connection", sync_with_a_bug)
    with caplog.at_level(logging.INFO):
        report = sync_due_connections(
            make_session_factory(engine), provider, cipher, now=DUE, initial_history_days=7
        )

    assert [(r.connection_id, r.outcome) for r in report.runs] == [
        (healthy.id, SyncOutcome.SUCCESS)
    ]
    assert report.crashed == [broken.id]
    stored = db.scalars(select(SyncRun.connection_id).where(SyncRun.started_at == DUE))
    assert list(stored) == [healthy.id]
    assert f"connection {broken.id}: sync crashed (RuntimeError)" in caplog.text
    assert BANK_DATA not in caplog.text


def test_a_missing_encryption_key_stops_the_whole_job(
    db: Session, engine: Engine, provider: FakeProvider, cipher: Cipher, user: User
) -> None:
    connect(db, provider, cipher, user)
    db.commit()

    with pytest.raises(MissingEncryptionKeyError):
        sync_due_connections(
            make_session_factory(engine), provider, Cipher(None), now=DUE, initial_history_days=7
        )
