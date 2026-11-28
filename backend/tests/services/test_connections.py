"""Connections as a use case: what the API cannot easily set up."""

import datetime as dt
from dataclasses import replace
from uuid import uuid7

from cryptography.fernet import Fernet
from sqlalchemy import Engine, select
from sqlalchemy.orm import Session

from spiccioli.crypto import Cipher
from spiccioli.db.models import Account, User
from spiccioli.db.session import make_session_factory
from spiccioli.domain.account import ConnectionStatus
from spiccioli.providers.fake import FAKE_ACCOUNT, FakeProvider
from spiccioli.services.connections import disconnect, list_connections
from spiccioli.services.mutations import RenameAccount
from spiccioli.services.sync import sync_due_connections
from tests.conftest import NOW
from tests.services.test_push import push
from tests.services.test_sync import connect, connect_another_bank


def test_a_connection_with_an_unreadable_session_can_still_be_disconnected(
    db: Session, provider: FakeProvider, cipher: Cipher, user: User
) -> None:
    connection = connect(db, provider, cipher, user)
    connection.encrypted_session = Cipher(Fernet.generate_key().decode()).encrypt("old-session")

    disconnect(db, provider, cipher, user, connection.id, purge=False, now=NOW)

    assert connection.status is ConnectionStatus.DISCONNECTED
    assert connection.encrypted_session is None
    assert connection.deleted_at == NOW
    assert provider.session_valid  # nothing to close with: the consent expires on its own


def test_connecting_the_same_bank_again_retires_the_old_connection(
    db: Session, provider: FakeProvider, cipher: Cipher, user: User
) -> None:
    old = connect(db, provider, cipher, user)

    new = connect(db, provider, cipher, user)  # "+" again instead of "Rinnova il permesso"

    assert [c.id for c in list_connections(db, provider, user)] == [new.id]
    assert old.status is ConnectionStatus.DISCONNECTED
    assert old.encrypted_session is None
    assert old.deleted_at == NOW
    assert [a.connection_id for a in db.scalars(select(Account))] == [new.id]


def test_connecting_again_keeps_the_name_i_gave_the_account(
    db: Session, provider: FakeProvider, cipher: Cipher, user: User
) -> None:
    connect(db, provider, cipher, user)
    account = db.scalars(select(Account)).one()
    push(db, user, RenameAccount(uuid7(), account.id, "Conto di casa"))

    connect(db, provider, cipher, user)

    assert db.scalars(select(Account.name)).all() == ["Conto di casa"]


def test_an_old_connection_that_keeps_some_accounts_stays(
    db: Session, provider: FakeProvider, cipher: Cipher, user: User
) -> None:
    second = replace(FAKE_ACCOUNT, uid="savings-uid", identification_hash="savings")
    provider.accounts = [FAKE_ACCOUNT, second]
    old = connect(db, provider, cipher, user)
    provider.accounts = [FAKE_ACCOUNT]  # the new consent covers only one of the two accounts

    new = connect(db, provider, cipher, user)

    assert {c.id for c in list_connections(db, provider, user)} == {old.id, new.id}
    assert old.status is ConnectionStatus.ACTIVE


def test_connections_of_another_provider_are_not_listed_nor_synced(
    db: Session, engine: Engine, provider: FakeProvider, cipher: Cipher, user: User
) -> None:
    leftover = connect(db, provider, cipher, user)
    leftover.provider = "enable_banking"  # made by a server running the other provider
    current = connect_another_bank(db, provider, cipher, user)
    db.commit()

    report = sync_due_connections(
        make_session_factory(engine),
        provider,
        cipher,
        now=NOW + dt.timedelta(hours=7),
        initial_history_days=7,
    )

    assert [c.id for c in list_connections(db, provider, user)] == [current.id]
    assert [r.connection_id for r in report.runs] == [current.id]
