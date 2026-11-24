"""Bank sync: gate → balances → transactions → ingest → record the run.

Every attempt leaves a SyncRun, blocked ones included; only runs that reached the
bank (`fetched`) count toward the daily limit.
"""

import datetime as dt
import logging

from sqlalchemy import func, select
from sqlalchemy.orm import Session, sessionmaker

from spiccioli.crypto import Cipher, MissingEncryptionKeyError, UnreadableSecretError
from spiccioli.db.models import BalanceSnapshot, Connection, SyncRun, User
from spiccioli.domain.account import ConnectionStatus
from spiccioli.domain.consent import consent_status
from spiccioli.domain.sync_policy import (
    SyncOutcome,
    SyncTrigger,
    fetch_from,
    sync_block,
)
from spiccioli.providers.base import BankProvider, ProviderError, SessionExpiredError
from spiccioli.services.errors import ConnectionNotActiveError
from spiccioli.services.ingest import ingest_rows

logger = logging.getLogger(__name__)


def sync_connection(
    session: Session,
    provider: BankProvider,
    cipher: Cipher,
    connection: Connection,
    trigger: SyncTrigger,
    *,
    now: dt.datetime,
    initial_history_days: int,
) -> SyncRun:
    if connection.status is not ConnectionStatus.ACTIVE or connection.expires_at is None:
        raise ConnectionNotActiveError
    _lock(session, connection)

    run = SyncRun(
        user_id=connection.user_id,
        connection_id=connection.id,
        trigger=trigger,
        started_at=now,
        fetched=False,
        outcome=SyncOutcome.SUCCESS,
    )
    session.add(run)

    block = sync_block(
        trigger,
        consent_status(connection.expires_at, now),
        _recent_fetches(session, connection, now),
        now,
    )
    if block is not None:
        run.outcome, run.block, run.finished_at = SyncOutcome.BLOCKED, block, now
        return run

    try:
        session_id = cipher.decrypt(connection.encrypted_session or "")
    except UnreadableSecretError:
        # Encrypted with another key: the session is lost, only a new consent brings it back.
        logger.warning("connection %s: stored session cannot be decrypted", connection.id)
        connection.status = ConnectionStatus.REVOKED
        run.outcome, run.error = SyncOutcome.FAILED, "stored session cannot be decrypted"
        run.finished_at = now
        return run

    last_synced_on = connection.last_synced_at.date() if connection.last_synced_at else None
    run.date_from = fetch_from(now.date(), last_synced_on, initial_history_days)
    if connection.cutoff_date is not None:
        run.date_from = max(run.date_from, connection.cutoff_date)
    run.fetched = True
    base_currency = session.get_one(User, connection.user_id).base_currency

    try:
        for account in connection.accounts:
            if account.deleted_at is not None or account.provider_uid is None:
                continue
            if account.currency != base_currency:
                logger.info("skipping account in a foreign currency (not supported yet)")
                continue
            for balance in provider.fetch_balances(session_id, account.provider_uid):
                session.add(
                    BalanceSnapshot(
                        user_id=account.user_id,
                        account_id=account.id,
                        amount=balance.amount.amount,
                        currency=balance.amount.currency,
                        balance_type=balance.balance_type,
                        observed_at=balance.observed_at or now,
                    )
                )
            page = provider.fetch_transactions(session_id, account.provider_uid, run.date_from)
            result = ingest_rows(session, account, page.rows, date_from=run.date_from, now=now)
            run.new_movements += result.new
            run.updated_movements += result.updated
            run.removed_movements += result.removed
            run.skipped_rows += page.skipped
    except SessionExpiredError:
        connection.status = ConnectionStatus.REVOKED
        run.outcome, run.error = SyncOutcome.FAILED, "session expired or revoked"
    except ProviderError as error:
        run.outcome, run.error = SyncOutcome.FAILED, str(error)[:200]
    else:
        connection.last_synced_at = now
    run.finished_at = now
    return run


def sync_due_connections(
    session_factory: sessionmaker[Session],
    provider: BankProvider,
    cipher: Cipher,
    *,
    now: dt.datetime,
    initial_history_days: int,
) -> list[SyncRun]:
    """The background job: try every active connection, each in its own transaction,
    so one failing bank does not undo or stop the others. The policy decides who actually runs.

    A connection that crashes is rolled back and logged by id and error type only (messages
    may carry bank data); a missing encryption key stops the job, since every one would fail."""
    with session_factory() as session:
        ids = list(
            session.scalars(
                select(Connection.id).where(
                    Connection.status == ConnectionStatus.ACTIVE, Connection.deleted_at.is_(None)
                )
            )
        )
    runs = []
    for connection_id in ids:
        try:
            with session_factory.begin() as session:
                runs.append(
                    sync_connection(
                        session,
                        provider,
                        cipher,
                        session.get_one(Connection, connection_id),
                        SyncTrigger.SCHEDULED,
                        now=now,
                        initial_history_days=initial_history_days,
                    )
                )
        except MissingEncryptionKeyError:
            raise
        except Exception as error:
            logger.error("connection %s: sync crashed (%s)", connection_id, type(error).__name__)
    return runs


def _recent_fetches(
    session: Session, connection: Connection, now: dt.datetime
) -> list[dt.datetime]:
    return list(
        session.scalars(
            select(SyncRun.started_at).where(
                SyncRun.connection_id == connection.id,
                SyncRun.fetched.is_(True),
                SyncRun.started_at > now - dt.timedelta(days=1),
            )
        )
    )


def _lock(session: Session, connection: Connection) -> None:
    """One sync per connection at a time (manual and scheduled may overlap)."""
    key = connection.id.int & 0x7FFF_FFFF_FFFF_FFFF
    session.execute(select(func.pg_advisory_xact_lock(key)))
