"""Device sync: devices pull what changed after a version, and push their edits.

Pull

Versions come from `db/versioning.py` and commit in order, so the user's committed
`change_seq` (the head) says "every row with a version up to here is visible". A pull reads
the head first, then the rows in (since, until] with until <= head: nothing can be missed.
A row rewritten in the meantime gets a version above until and arrives with the next pull.

Pages are cut between versions, never inside one, so a movement and its splits (one block,
one version) always arrive together. Deleted rows are included: devices remove them.

Push

Every mutation sets a value ("title is X", "the splits are these"), so applying it twice is
the same as once: a device that lost the answer just sends the batch again. Titles and reviews
are last writer wins. Splits are a block guarded by the version the device started from: if
another device changed them since, the edit is a conflict and the server's block wins. The
block's version (`splits_version`) changes only when the splits do, so a new title or the bank
settling the movement is not a conflict. Categories are last writer wins too: a device sends the
whole category. Devices write meaning only: facts stay the server's.
"""

import datetime as dt
from collections import defaultdict
from collections.abc import Iterable, Sequence
from dataclasses import dataclass, field
from decimal import Decimal
from enum import StrEnum
from uuid import UUID

from sqlalchemy import func, literal_column, select, union_all
from sqlalchemy.orm import Session

from spiccioli.db.base import SyncedMixin
from spiccioli.db.models import (
    Account,
    BalanceSnapshot,
    Category,
    Connection,
    Movement,
    Split,
    User,
)
from spiccioli.domain.categories import CategoryKind, CategoryNode, check_category, clean_name
from spiccioli.domain.errors import CurrencyMismatchError, SplitsDoNotAddUpError
from spiccioli.domain.money import Money
from spiccioli.domain.movement import ClassifiedBy, Review, SplitKind, check_splits_add_up

# The rows a page counts. Splits travel inside their movement, which shares their version.
_PAGED: tuple[type[SyncedMixin], ...] = (Connection, Account, BalanceSnapshot, Category, Movement)


@dataclass(frozen=True, slots=True)
class ChangeSet:
    until: int  # pass it back as `since` next time
    has_more: bool
    connections: list[Connection] = field(default_factory=list)
    accounts: list[Account] = field(default_factory=list)
    balances: list[BalanceSnapshot] = field(default_factory=list)
    categories: list[Category] = field(default_factory=list)
    movements: list[Movement] = field(default_factory=list)
    splits: dict[UUID, list[Split]] = field(default_factory=dict)  # live splits per movement
    splits_version: dict[UUID, int] = field(default_factory=dict)  # per movement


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
    return ChangeSet(
        until=until,
        has_more=until < head,
        connections=changed(Connection),
        accounts=changed(Account),
        balances=changed(BalanceSnapshot),
        categories=changed(Category),
        movements=movements,
        splits=_live_splits(session, movement_ids),
        splits_version=splits_versions(session, movement_ids),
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


# --- push ------------------------------------------------------------------------------------


@dataclass(frozen=True, slots=True)
class SetTitle:
    id: UUID  # the mutation's id, created on the device
    movement_id: UUID
    title: str | None


@dataclass(frozen=True, slots=True)
class SetReview:
    id: UUID
    movement_id: UUID
    review: Review


@dataclass(frozen=True, slots=True)
class SplitDraft:
    id: UUID  # created on the device for a new split; the existing id to change one
    amount: Decimal  # in the movement's currency
    kind: SplitKind | None
    classified_by: ClassifiedBy
    category_id: UUID | None = None


@dataclass(frozen=True, slots=True)
class ReplaceSplits:
    id: UUID
    movement_id: UUID
    base_splits_version: int  # the block the device edited
    splits: tuple[SplitDraft, ...]


@dataclass(frozen=True, slots=True)
class UpsertCategory:
    """The whole category: a new one (id created on the device) or the new value of one."""

    id: UUID
    category_id: UUID
    parent_id: UUID | None
    kind: CategoryKind
    name: str | None  # None keeps a default category's translated name
    position: int
    archived: bool


type MovementMutation = SetTitle | SetReview | ReplaceSplits
type Mutation = MovementMutation | UpsertCategory


class Outcome(StrEnum):
    APPLIED = "applied"
    CONFLICT = "conflict"  # someone else changed it first: the server's version wins
    REJECTED = "rejected"  # can never be applied: the device drops it


class Rejection(StrEnum):
    NOT_FOUND = "not_found"
    SPLITS_DO_NOT_ADD_UP = "splits_do_not_add_up"
    SPLIT_OF_ANOTHER_MOVEMENT = "split_of_another_movement"
    CATEGORY_NOT_FOUND = "category_not_found"
    PARENT_NOT_FOUND = "parent_not_found"
    # From domain/categories.CategoryProblem, same values.
    TOO_DEEP = "too_deep"
    KIND_CHANGED = "kind_changed"
    KIND_MISMATCH_PARENT = "kind_mismatch_parent"
    NAME_REQUIRED = "name_required"


@dataclass(frozen=True, slots=True)
class MutationResult:
    id: UUID
    outcome: Outcome
    rejection: Rejection | None = None
    splits_version: int | None = None  # after an applied ReplaceSplits: the device's new base


def apply_mutations(
    session: Session, user: User, mutations: Sequence[Mutation], *, now: dt.datetime
) -> list[MutationResult]:
    """Apply a device's batch in order, in the caller's transaction. One result per mutation."""
    batch = _Batch(session, user, now)
    return [batch.apply(mutation) for mutation in mutations]


class _Batch:
    def __init__(self, session: Session, user: User, now: dt.datetime) -> None:
        self.session = session
        self.user = user
        self.now = now
        # The block version each movement had before this batch: a later mutation in the same
        # batch was built on top of an earlier one from the same device, not a conflict.
        self.base_versions: dict[UUID, int] = {}

    def apply(self, mutation: Mutation) -> MutationResult:
        if isinstance(mutation, UpsertCategory):
            return self._upsert_category(mutation)
        movement = self._live_movement(mutation.movement_id)
        if movement is None:
            return MutationResult(mutation.id, Outcome.REJECTED, Rejection.NOT_FOUND)
        match mutation:
            case SetTitle(title=title):
                movement.title = (title or "").strip() or None
            case SetReview(review=review):
                movement.review = review
            case ReplaceSplits():
                return self._replace_splits(movement, mutation)
        return MutationResult(mutation.id, Outcome.APPLIED)

    def _replace_splits(self, movement: Movement, mutation: ReplaceSplits) -> MutationResult:
        current = {split.id: split for split in self._live_splits(movement.id)}
        if _same_block(current.values(), mutation.splits):  # e.g. a batch sent twice
            return self._applied(mutation, movement.id)
        if movement.id not in self.base_versions:
            self.base_versions[movement.id] = splits_versions(self.session, [movement.id]).get(
                movement.id, 0
            )
        if self.base_versions[movement.id] != mutation.base_splits_version:
            return MutationResult(mutation.id, Outcome.CONFLICT)
        try:
            check_splits_add_up(
                Money(movement.amount, movement.currency),
                [Money(draft.amount, movement.currency) for draft in mutation.splits],
            )
        except SplitsDoNotAddUpError, CurrencyMismatchError:
            return MutationResult(mutation.id, Outcome.REJECTED, Rejection.SPLITS_DO_NOT_ADD_UP)
        if self._belong_elsewhere({d.id for d in mutation.splits} - current.keys()):
            return MutationResult(
                mutation.id, Outcome.REJECTED, Rejection.SPLIT_OF_ANOTHER_MOVEMENT
            )
        category_ids = {d.category_id for d in mutation.splits if d.category_id is not None}
        if any(self._live_category(c) is None for c in category_ids):
            return MutationResult(mutation.id, Outcome.REJECTED, Rejection.CATEGORY_NOT_FOUND)

        for draft in mutation.splits:
            split = current.pop(draft.id, None)
            if split is None:
                split = Split(
                    id=draft.id,
                    user_id=self.user.id,
                    movement_id=movement.id,
                    currency=movement.currency,
                )
                self.session.add(split)
            split.amount = draft.amount
            split.kind = draft.kind
            split.classified_by = draft.classified_by
            split.category_id = draft.category_id
        for removed in current.values():
            removed.deleted_at = self.now
        return self._applied(mutation, movement.id)

    def _applied(self, mutation: ReplaceSplits, movement_id: UUID) -> MutationResult:
        self.session.flush()  # stamps the new block version
        version = splits_versions(self.session, [movement_id])[movement_id]
        return MutationResult(mutation.id, Outcome.APPLIED, splits_version=version)

    def _upsert_category(self, mutation: UpsertCategory) -> MutationResult:
        category = self.session.get(Category, mutation.category_id)
        if category is not None and self._live_category(category.id) is None:
            return MutationResult(mutation.id, Outcome.REJECTED, Rejection.NOT_FOUND)
        parent = None
        if mutation.parent_id is not None:
            parent = self._live_category(mutation.parent_id)
            if parent is None:
                return MutationResult(mutation.id, Outcome.REJECTED, Rejection.PARENT_NOT_FOUND)
        name = clean_name(mutation.name)
        problem = check_category(
            CategoryNode(mutation.category_id, mutation.kind, mutation.parent_id),
            name=name,
            is_default=category is not None and category.key is not None,
            previous=_node(category) if category is not None else None,
            parent=_node(parent) if parent is not None else None,
            has_children=self._has_children(mutation.category_id),
        )
        if problem is not None:
            return MutationResult(mutation.id, Outcome.REJECTED, Rejection(problem.value))

        if category is None:
            category = Category(id=mutation.category_id, user_id=self.user.id, kind=mutation.kind)
            self.session.add(category)
        category.parent_id = mutation.parent_id
        category.name = name
        category.position = mutation.position
        if not mutation.archived:
            category.archived_at = None
        elif category.archived_at is None:
            category.archived_at = self.now
        self.session.flush()  # a split later in the batch may use it
        return MutationResult(mutation.id, Outcome.APPLIED)

    def _live_category(self, category_id: UUID) -> Category | None:
        category = self.session.get(Category, category_id)
        if category is None or category.user_id != self.user.id or category.deleted_at:
            return None
        return category

    def _has_children(self, category_id: UUID) -> bool:
        child = select(Category.id).where(
            Category.parent_id == category_id, Category.deleted_at.is_(None)
        )
        return self.session.scalar(child.limit(1)) is not None

    def _live_movement(self, movement_id: UUID) -> Movement | None:
        movement = self.session.get(Movement, movement_id)
        if movement is None or movement.user_id != self.user.id or movement.deleted_at:
            return None
        return movement

    def _live_splits(self, movement_id: UUID) -> list[Split]:
        return list(
            self.session.scalars(
                select(Split).where(Split.movement_id == movement_id, Split.deleted_at.is_(None))
            )
        )

    def _belong_elsewhere(self, new_ids: set[UUID]) -> bool:
        """A "new" split id that already exists: another movement's, or a deleted one."""
        if not new_ids:
            return False
        return (
            self.session.scalar(select(Split.id).where(Split.id.in_(new_ids)).limit(1)) is not None
        )


def _same_block(current: Iterable[Split], drafts: Sequence[SplitDraft]) -> bool:
    def key(split: Split | SplitDraft) -> tuple[object, ...]:
        return (split.id, split.amount, split.kind, split.classified_by, split.category_id)

    return {key(s) for s in current} == {key(d) for d in drafts}


def _node(category: Category) -> CategoryNode:
    return CategoryNode(category.id, category.kind, category.parent_id)
