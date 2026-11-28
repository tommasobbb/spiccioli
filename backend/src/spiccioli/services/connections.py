"""Bank connections: authorize, complete, renew, disconnect."""

import contextlib
import datetime as dt
import secrets
from dataclasses import dataclass
from uuid import UUID

from sqlalchemy import select
from sqlalchemy.orm import Session

from spiccioli.crypto import Cipher, UnreadableSecretError
from spiccioli.db.models import Account, Connection, Movement, SyncRun, User
from spiccioli.domain.account import ConnectionStatus, Feed, bank_account_name
from spiccioli.domain.consent import CONSENT_DURATION
from spiccioli.domain.sync_policy import SyncTrigger
from spiccioli.providers.base import BankProvider, Grant, ProviderError
from spiccioli.services.errors import AuthorizationFailedError, NotFoundError
from spiccioli.services.sync import sync_connection


@dataclass(frozen=True, slots=True)
class AuthorizationStart:
    connection_id: UUID
    authorization_url: str


def start_connection(
    session: Session,
    provider: BankProvider,
    user: User,
    *,
    institution: str,
    country: str,
    now: dt.datetime,
) -> AuthorizationStart:
    _drop_abandoned_attempts(session, user, institution, now)
    connection = Connection(
        user_id=user.id,
        provider=provider.name,
        institution=institution,
        country=country.upper(),
        status=ConnectionStatus.PENDING,
    )
    session.add(connection)
    session.flush()
    return _authorize(provider, connection, now)


def reauthorize(
    session: Session, provider: BankProvider, user: User, connection_id: UUID, *, now: dt.datetime
) -> AuthorizationStart:
    """Renew an expiring or revoked consent on the same connection: accounts are kept."""
    return _authorize(provider, get_connection(session, user, connection_id), now)


def complete_connection(
    session: Session,
    provider: BankProvider,
    cipher: Cipher,
    *,
    state: str,
    code: str | None,
    error: str | None,
    now: dt.datetime,
    initial_history_days: int,
) -> tuple[Connection, SyncRun | None]:
    """Handle the bank's redirect. The unguessable `state` identifies the connection."""
    connection = session.scalars(
        select(Connection).where(Connection.auth_state == state, Connection.deleted_at.is_(None))
    ).first()
    if connection is None:
        raise NotFoundError("unknown or already used authorization")
    if error is not None or not code:
        raise AuthorizationFailedError("the bank did not authorize access")
    try:
        grant = provider.complete_authorization(code)
    except ProviderError as provider_error:
        raise AuthorizationFailedError("the bank authorization could not be completed") from (
            provider_error
        )

    connection.auth_state = None
    connection.status = ConnectionStatus.ACTIVE
    connection.encrypted_session = cipher.encrypt(grant.session_id)
    connection.expires_at = grant.expires_at
    if connection.cutoff_date is None:
        connection.cutoff_date = now.date() - dt.timedelta(days=initial_history_days)
    _attach_accounts(session, provider, cipher, connection, grant, now)
    session.flush()

    # The bank gives the most data right after consent: sync immediately.
    run = sync_connection(
        session,
        provider,
        cipher,
        connection,
        SyncTrigger.INITIAL,
        now=now,
        initial_history_days=initial_history_days,
    )
    return connection, run


def disconnect(
    session: Session,
    provider: BankProvider,
    cipher: Cipher,
    user: User,
    connection_id: UUID,
    *,
    purge: bool,
    now: dt.datetime,
) -> None:
    """Remove a connection. With `purge`, its accounts and movements go too (soft delete)."""
    connection = get_connection(session, user, connection_id)
    _retire(provider, cipher, connection, now)
    if purge:
        for account in connection.accounts:
            account.deleted_at = now
            for movement in session.scalars(
                select(Movement).where(Movement.account_id == account.id)
            ):
                movement.deleted_at = now


def list_connections(session: Session, provider: BankProvider, user: User) -> list[Connection]:
    """Only the connections of the provider in use: another provider's ones cannot be synced."""
    return list(
        session.scalars(
            select(Connection)
            .where(
                Connection.user_id == user.id,
                Connection.provider == provider.name,
                Connection.deleted_at.is_(None),
            )
            .order_by(Connection.created_at)
        )
    )


def get_connection(session: Session, user: User, connection_id: UUID) -> Connection:
    connection = session.get(Connection, connection_id)
    if connection is None or connection.user_id != user.id or connection.deleted_at is not None:
        raise NotFoundError("connection not found")
    return connection


def _authorize(
    provider: BankProvider, connection: Connection, now: dt.datetime
) -> AuthorizationStart:
    connection.auth_state = secrets.token_urlsafe(32)
    url = provider.start_authorization(
        institution=connection.institution,
        country=connection.country,
        state=connection.auth_state,
        valid_until=now + CONSENT_DURATION,
    )
    return AuthorizationStart(connection_id=connection.id, authorization_url=url)


def _drop_abandoned_attempts(
    session: Session, user: User, institution: str, now: dt.datetime
) -> None:
    """Starting again with a bank replaces earlier attempts that never got consent."""
    for abandoned in session.scalars(
        select(Connection).where(
            Connection.user_id == user.id,
            Connection.institution == institution,
            Connection.status == ConnectionStatus.PENDING,
            Connection.deleted_at.is_(None),
        )
    ):
        abandoned.auth_state = None
        abandoned.deleted_at = now


def _attach_accounts(
    session: Session,
    provider: BankProvider,
    cipher: Cipher,
    connection: Connection,
    grant: Grant,
    now: dt.datetime,
) -> None:
    """Upsert by identification_hash: a renewed consent finds the same accounts again.

    Connecting the same bank again (instead of renewing) moves its accounts here: an older
    connection left with no accounts is retired, so the bank is not listed twice."""
    previous: set[Connection] = set()
    user = session.get(User, connection.user_id)
    base_currency = user.base_currency if user is not None else "EUR"
    for remote in grant.accounts:
        account = session.scalars(
            select(Account).where(
                Account.user_id == connection.user_id,
                Account.identification_hash == remote.identification_hash,
            )
        ).first()
        if account is None:
            account = Account(
                user_id=connection.user_id,
                identification_hash=remote.identification_hash,
                feed=Feed.BANK,
                # only when it is new: afterwards the name is mine (RenameAccount)
                name=bank_account_name(
                    product=remote.product,
                    institution=connection.institution,
                    currency=remote.currency,
                    base_currency=base_currency,
                ),
            )
            session.add(account)
        if account.connection is not None and account.connection is not connection:
            previous.add(account.connection)
        account.connection = connection
        account.provider_uid = remote.uid
        account.type = remote.type
        account.currency = remote.currency
        account.deleted_at = None
    for old in previous:
        if old.deleted_at is None and all(a.deleted_at is not None for a in old.accounts):
            _retire(provider, cipher, old, now)


def _retire(
    provider: BankProvider, cipher: Cipher, connection: Connection, now: dt.datetime
) -> None:
    if connection.encrypted_session:
        # best effort: the consent expires on its own anyway, and a session encrypted with
        # another key cannot be closed but must not keep the connection alive
        with contextlib.suppress(ProviderError, UnreadableSecretError):
            provider.close_session(cipher.decrypt(connection.encrypted_session))
    connection.status = ConnectionStatus.DISCONNECTED
    connection.encrypted_session = None
    connection.deleted_at = now
