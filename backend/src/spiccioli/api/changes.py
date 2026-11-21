"""Device sync: devices pull what changed after the version they have, and push their edits."""

from decimal import Decimal
from typing import Annotated

from fastapi import APIRouter, Query

from spiccioli.api.deps import NowDep, SessionDep, UserDep
from spiccioli.api.schemas import (
    ChangesOut,
    MutationIn,
    MutationResultOut,
    PushIn,
    PushOut,
    SetReviewIn,
    SetTitleIn,
    SyncedAccount,
    SyncedBalance,
    SyncedCategory,
    SyncedConnection,
    SyncedMovement,
    SyncedSplit,
    UpsertCategoryIn,
    amount_str,
)
from spiccioli.db.models import Account, BalanceSnapshot, Category, Connection, Movement, Split
from spiccioli.services.changes import pull_changes
from spiccioli.services.mutations import (
    Mutation,
    ReplaceSplits,
    SetReview,
    SetTitle,
    SplitDraft,
    UpsertCategory,
)
from spiccioli.services.push import apply_mutations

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
        categories=[_category(c) for c in changes.categories],
        movements=[
            _movement(
                m,
                changes.splits.get(m.id, []),
                changes.splits_version.get(m.id, 0),
                user.base_currency,
            )
            for m in changes.movements
        ],
    )


@router.post("/changes")
def push_changes(body: PushIn, session: SessionDep, user: UserDep, now: NowDep) -> PushOut:
    """Apply a device's edits in order. Each one is `applied`, a `conflict` (another device
    changed it first: drop the edit, the next pull brings the winner) or `rejected` (it can never
    apply: drop it). Sending the same batch again is safe."""
    results = apply_mutations(session, user, [_mutation(m) for m in body.mutations], now=now)
    return PushOut(
        results=[
            MutationResultOut(
                id=r.id, outcome=r.outcome, rejection=r.rejection, splits_version=r.splits_version
            )
            for r in results
        ]
    )


def _mutation(m: MutationIn) -> Mutation:
    match m:
        case SetTitleIn():
            return SetTitle(m.id, m.movement_id, m.title)
        case SetReviewIn():
            return SetReview(m.id, m.movement_id, m.review)
        case UpsertCategoryIn():
            return UpsertCategory(
                m.id, m.category_id, m.parent_id, m.kind, m.name, m.position, m.archived
            )
        case _:
            return ReplaceSplits(
                m.id,
                m.movement_id,
                m.base_splits_version,
                tuple(
                    SplitDraft(s.id, Decimal(s.amount), s.kind, s.classified_by, s.category_id)
                    for s in m.splits
                ),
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


def _category(c: Category) -> SyncedCategory:
    return SyncedCategory(
        id=c.id,
        parent_id=c.parent_id,
        kind=c.kind,
        key=c.key,
        name=c.name,
        position=c.position,
        archived_at=c.archived_at,
        version=c.version,
        deleted_at=c.deleted_at,
    )


def _movement(
    m: Movement, splits: list[Split], splits_version: int, base_currency: str
) -> SyncedMovement:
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
        base_currency=base_currency,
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
                category_id=s.category_id,
            )
            for s in splits
        ],
        splits_version=splits_version,
        version=m.version,
        deleted_at=m.deleted_at,
    )
