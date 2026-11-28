"""Device sync: devices pull what changed after a version, and push their edits.

Pull

Versions come from `db/versioning.py` and commit in order, so the user's committed
`change_seq` (the head) says "every row with a version up to here is visible". A pull reads
the head first, then the rows in (since, until] with until <= head: nothing can be missed.
A row rewritten in the meantime gets a version above until and arrives with the next pull.

Pages are cut between versions, never inside one, so a movement and its splits (one block,
one version) always arrive together, a refund split with the expenses it pays back. Deleted
rows are included: devices remove them.

A movement that another one was merged into also says what it is merged with and what I had
typed (`MergedPart`): the device deleted the merged one, and needs both to separate them again.

Pushing edits lives in push.py.
"""

import datetime as dt
from collections import defaultdict
from collections.abc import Sequence
from dataclasses import dataclass, field
from decimal import Decimal
from uuid import UUID

from sqlalchemy import func, literal_column, select, union_all
from sqlalchemy.orm import Session

from spiccioli.db.base import SyncedMixin
from spiccioli.db.models import (
    Account,
    AdvanceDebtor,
    BalanceSnapshot,
    Category,
    Connection,
    DismissedSuggestion,
    Event,
    Movement,
    Person,
    Preferences,
    RefundAllocation,
    Rule,
    Split,
    User,
)

# The rows a page counts. Splits travel inside their movement, which shares their version.
_PAGED: tuple[type[SyncedMixin], ...] = (
    Connection,
    Account,
    BalanceSnapshot,
    Category,
    Person,
    Event,
    Rule,
    DismissedSuggestion,
    Preferences,
    Movement,
)


@dataclass(frozen=True, slots=True)
class MergedPart:
    """The last movement merged into a survivor, and the facts I had typed: those of the merged
    one, or the ones the survivor kept when the source's facts replaced them."""

    merged_id: UUID
    date: dt.date
    amount: Decimal
    counterparty: str | None
    description: str


@dataclass(frozen=True, slots=True)
class ChangeSet:
    until: int  # pass it back as `since` next time
    has_more: bool
    connections: list[Connection] = field(default_factory=list)
    accounts: list[Account] = field(default_factory=list)
    balances: list[BalanceSnapshot] = field(default_factory=list)
    categories: list[Category] = field(default_factory=list)
    people: list[Person] = field(default_factory=list)
    events: list[Event] = field(default_factory=list)
    rules: list[Rule] = field(default_factory=list)
    dismissed_suggestions: list[DismissedSuggestion] = field(default_factory=list)
    preferences: Preferences | None = None  # one row per user: only when it changed
    movements: list[Movement] = field(default_factory=list)
    splits: dict[UUID, list[Split]] = field(default_factory=dict)  # live splits per movement
    # Live allocations per refund split: they travel inside it.
    allocations: dict[UUID, list[RefundAllocation]] = field(default_factory=dict)
    # Live debtors per expense split, in the order I listed them: they travel inside it.
    debtors: dict[UUID, list[AdvanceDebtor]] = field(default_factory=dict)
    splits_version: dict[UUID, int] = field(default_factory=dict)  # per movement
    merges: dict[UUID, MergedPart] = field(default_factory=dict)  # per survivor


def pull_changes(session: Session, user: User, *, since: int, limit: int) -> ChangeSet:
    head = session.scalars(select(User.change_seq).where(User.id == user.id)).one()
    if since >= head:
        return ChangeSet(until=max(since, head), has_more=False)
    until = _page_end(session, user.id, since=since, head=head, limit=limit)

    def changed[T: SyncedMixin](model: type[T]) -> list[T]:
        return list(
            session.scalars(
                select(model)
                .where(model.user_id == user.id, model.version > since, model.version <= until)
                .order_by(model.version, model.id)
            )
        )

    movements = changed(Movement)
    movement_ids = [m.id for m in movements]
    splits = _live_splits(session, movement_ids)
    split_ids = [s.id for ss in splits.values() for s in ss]
    return ChangeSet(
        until=until,
        has_more=until < head,
        connections=changed(Connection),
        accounts=changed(Account),
        balances=changed(BalanceSnapshot),
        categories=changed(Category),
        people=changed(Person),
        events=changed(Event),
        rules=changed(Rule),
        dismissed_suggestions=changed(DismissedSuggestion),
        preferences=next(iter(changed(Preferences)), None),
        movements=movements,
        splits=splits,
        allocations=_live_allocations(session, split_ids),
        debtors=_live_debtors(session, split_ids),
        splits_version=splits_versions(session, movement_ids),
        merges=_merges(session, [m for m in movements if m.deleted_at is None]),
    )


def _merges(session: Session, survivors: list[Movement]) -> dict[UUID, MergedPart]:
    if not survivors:
        return {}
    by_id = {m.id: m for m in survivors}
    merges: dict[UUID, MergedPart] = {}
    for merged in session.scalars(  # the latest merge last, so it wins
        select(Movement)
        .where(Movement.merged_into.in_(by_id))
        .order_by(Movement.deleted_at, Movement.id)
    ):
        if merged.merged_into is not None:
            merges[merged.merged_into] = _merged_part(by_id[merged.merged_into], merged)
    return merges


def _merged_part(survivor: Movement, merged: Movement) -> MergedPart:
    typed = survivor.manual_facts
    if typed is None:  # the source's movement survived: mine is the merged one, untouched
        return MergedPart(
            merged.id, merged.date, merged.amount, merged.counterparty, merged.description
        )
    return MergedPart(
        merged.id,
        dt.date.fromisoformat(typed["date"]),
        Decimal(typed["amount"]),
        typed["counterparty"],
        typed["description"],
    )


def _page_end(session: Session, user_id: UUID, *, since: int, head: int, limit: int) -> int:
    """The highest version such that (since, version] holds about `limit` rows: whole versions
    only, and at least one even if it alone is bigger than the limit."""
    versions = union_all(
        *(
            select(model.version.label("version")).where(
                model.user_id == user_id, model.version > since, model.version <= head
            )
            for model in _PAGED
        )
    ).subquery()
    counts = session.execute(
        select(versions.c.version, func.count(literal_column("*")))
        .group_by(versions.c.version)
        .order_by(versions.c.version)
        .limit(limit + 1)
    ).all()
    until, total = since, 0
    for version, count in counts:
        if total and total + count > limit:
            return until
        until, total = version, total + count
    # Every remaining version fits. Versions with no rows left (rewritten later) are skipped.
    return head if len(counts) <= limit else until


def _live_splits(session: Session, movement_ids: list[UUID]) -> dict[UUID, list[Split]]:
    splits: dict[UUID, list[Split]] = defaultdict(list)
    if not movement_ids:
        return splits
    for split in session.scalars(
        select(Split)
        .where(Split.movement_id.in_(movement_ids), Split.deleted_at.is_(None))
        .order_by(Split.created_at, Split.id)
    ):
        splits[split.movement_id].append(split)
    return splits


def _live_allocations(
    session: Session, split_ids: list[UUID]
) -> dict[UUID, list[RefundAllocation]]:
    allocations: dict[UUID, list[RefundAllocation]] = defaultdict(list)
    if not split_ids:
        return allocations
    for allocation in session.scalars(
        select(RefundAllocation)
        .where(
            RefundAllocation.refund_split_id.in_(split_ids),
            RefundAllocation.deleted_at.is_(None),
        )
        .order_by(RefundAllocation.created_at, RefundAllocation.id)
    ):
        allocations[allocation.refund_split_id].append(allocation)
    return allocations


def _live_debtors(session: Session, split_ids: list[UUID]) -> dict[UUID, list[AdvanceDebtor]]:
    debtors: dict[UUID, list[AdvanceDebtor]] = defaultdict(list)
    if not split_ids:
        return debtors
    for debtor in session.scalars(
        select(AdvanceDebtor)
        .where(AdvanceDebtor.split_id.in_(split_ids), AdvanceDebtor.deleted_at.is_(None))
        .order_by(AdvanceDebtor.position, AdvanceDebtor.id)
    ):
        debtors[debtor.split_id].append(debtor)
    return debtors


def splits_versions(session: Session, movement_ids: Sequence[UUID]) -> dict[UUID, int]:
    """The version of each movement's split block: the last write to any of its splits,
    deleted ones included (removing a split changes the block)."""
    if not movement_ids:
        return {}
    rows = session.execute(
        select(Split.movement_id, func.max(Split.version))
        .where(Split.movement_id.in_(movement_ids))
        .group_by(Split.movement_id)
    )
    return {movement_id: version for movement_id, version in rows}
