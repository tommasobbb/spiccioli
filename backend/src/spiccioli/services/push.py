"""Device edits (POST /v1/changes): apply a batch of mutations in order.

Titles and reviews are last writer wins. Splits are a block guarded by the version the device
started from: if another device changed them since, the edit is a conflict and the server's
block wins. The block's version (`splits_version`) changes only when the splits do, so a new
title or the bank settling the movement is not a conflict. Categories are last writer wins too:
a device sends the whole category. Devices write meaning only: facts stay the server's.
"""

import datetime as dt
from collections.abc import Iterable, Sequence
from uuid import UUID

from sqlalchemy import select
from sqlalchemy.orm import Session

from spiccioli.db.models import Category, Movement, Split, User
from spiccioli.domain.categories import CategoryNode, check_category, clean_name
from spiccioli.domain.errors import CurrencyMismatchError, SplitsDoNotAddUpError
from spiccioli.domain.money import Money
from spiccioli.domain.movement import check_splits_add_up
from spiccioli.services.changes import splits_versions
from spiccioli.services.mutations import (
    DeleteRule,
    Mutation,
    MutationResult,
    Outcome,
    Rejection,
    ReplaceSplits,
    SetReview,
    SetTitle,
    SplitDraft,
    UpsertCategory,
    UpsertRule,
)
from spiccioli.services.rules import delete_rule, upsert_rule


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
        match mutation:
            case UpsertCategory():
                return self._upsert_category(mutation)
            case UpsertRule():
                return upsert_rule(self.session, self.user, mutation, now=self.now)
            case DeleteRule():
                return delete_rule(self.session, self.user, mutation, now=self.now)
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
