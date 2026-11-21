"""Device sync: what changed for a user after a given version.

Versions come from `db/versioning.py` and commit in order, so the user's committed
`change_seq` (the head) says "every row with a version up to here is visible". A pull reads
the head first, then the rows in (since, until] with until <= head: nothing can be missed.
A row rewritten in the meantime gets a version above until and arrives with the next pull.

Pages are cut between versions, never inside one, so a movement and its splits (one block,
one version) always arrive together. Deleted rows are included: devices remove them.
"""

from collections import defaultdict
from dataclasses import dataclass, field
from uuid import UUID

from sqlalchemy import func, literal_column, select, union_all
from sqlalchemy.orm import Session

from spiccioli.db.base import SyncedMixin
from spiccioli.db.models import Account, BalanceSnapshot, Connection, Movement, Split, User

# The rows a page counts. Splits travel inside their movement, which shares their version.
_PAGED: tuple[type[SyncedMixin], ...] = (Connection, Account, BalanceSnapshot, Movement)


@dataclass(frozen=True, slots=True)
class ChangeSet:
    until: int  # pass it back as `since` next time
    has_more: bool
    connections: list[Connection] = field(default_factory=list)
    accounts: list[Account] = field(default_factory=list)
    balances: list[BalanceSnapshot] = field(default_factory=list)
    movements: list[Movement] = field(default_factory=list)
    splits: dict[UUID, list[Split]] = field(default_factory=dict)  # live splits per movement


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
    return ChangeSet(
        until=until,
        has_more=until < head,
        connections=changed(Connection),
        accounts=changed(Account),
        balances=changed(BalanceSnapshot),
        movements=movements,
        splits=_live_splits(session, [m.id for m in movements]),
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
