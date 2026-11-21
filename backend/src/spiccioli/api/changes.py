"""Device sync: devices pull what changed after the version they already have."""

from typing import Annotated

from fastapi import APIRouter, Query

from spiccioli.api.deps import SessionDep, UserDep
from spiccioli.api.schemas import (
    ChangesOut,
    SyncedAccount,
    SyncedBalance,
    SyncedConnection,
    SyncedMovement,
    SyncedSplit,
    amount_str,
)
from spiccioli.db.models import Account, BalanceSnapshot, Connection, Movement, Split
from spiccioli.services.changes import pull_changes

router = APIRouter(tags=["sync"])


@router.get("/changes")
def get_changes(
    session: SessionDep,
    user: UserDep,
    since: Annotated[int, Query(ge=0)] = 0,
    limit: Annotated[int, Query(ge=1, le=1000)] = 500,
) -> ChangesOut:
    """Rows changed after version `since`, deleted ones included. Start from 0; keep calling
    with `since=until` while `has_more`. A movement always arrives with all its splits."""
    changes = pull_changes(session, user, since=since, limit=limit)
    return ChangesOut(
        until=changes.until,
        has_more=changes.has_more,
        connections=[_connection(c) for c in changes.connections],
        accounts=[_account(a) for a in changes.accounts],
        balances=[_balance(b) for b in changes.balances],
        movements=[_movement(m, changes.splits.get(m.id, [])) for m in changes.movements],
    )


def _connection(c: Connection) -> SyncedConnection:
    return SyncedConnection(
        id=c.id,
        institution=c.institution,
        country=c.country,
        status=c.status,
        expires_at=c.expires_at,
        last_synced_at=c.last_synced_at,
        version=c.version,
        deleted_at=c.deleted_at,
    )


def _account(a: Account) -> SyncedAccount:
    return SyncedAccount(
        id=a.id,
        connection_id=a.connection_id,
        name=a.name,
        type=a.type,
        feed=a.feed,
        currency=a.currency,
        version=a.version,
        deleted_at=a.deleted_at,
    )


def _balance(b: BalanceSnapshot) -> SyncedBalance:
    return SyncedBalance(
        id=b.id,
        account_id=b.account_id,
        amount=amount_str(b.amount),
        currency=b.currency,
        balance_type=b.balance_type,
        observed_at=b.observed_at,
        version=b.version,
        deleted_at=b.deleted_at,
    )


def _movement(m: Movement, splits: list[Split]) -> SyncedMovement:
    return SyncedMovement(
        id=m.id,
        account_id=m.account_id,
        source_record_id=m.source_record_id,
        date=m.date,
        booking_date=m.booking_date,
        amount=amount_str(m.amount),
        currency=m.currency,
        original_amount=amount_str(m.original_amount) if m.original_amount is not None else None,
        original_currency=m.original_currency,
        base_amount=amount_str(m.base_amount),
        counterparty=m.counterparty,
        description=m.description,
        title=m.title,
        status=m.status,
        origin=m.origin,
        review=m.review,
        merged_into=m.merged_into,
        transfer_with=m.transfer_with,
        created_at=m.created_at,
        splits=[
            SyncedSplit(
                id=s.id,
                amount=amount_str(s.amount),
                currency=s.currency,
                kind=s.kind,
                classified_by=s.classified_by,
            )
            for s in splits
        ],
        version=m.version,
        deleted_at=m.deleted_at,
    )
