"""Pushing categories (last writer wins, tree rules) and classifying splits with them."""

from decimal import Decimal
from uuid import UUID, uuid7

import pytest
from sqlalchemy.orm import Session

from spiccioli.db.models import Category, Split, User
from spiccioli.domain.categories import CategoryKind
from spiccioli.domain.movement import ClassifiedBy, SplitKind
from spiccioli.services.categories import seed_default_categories
from spiccioli.services.changes import pull_changes
from spiccioli.services.mutations import (
    Outcome,
    Rejection,
    ReplaceSplits,
    SplitDraft,
    UpsertCategory,
)
from tests.conftest import NOW
from tests.db.factories import seed
from tests.services.test_push import live_splits, push

EXPENSE, INCOME = CategoryKind.EXPENSE, CategoryKind.INCOME


def upsert(
    category_id: UUID | None = None,
    *,
    parent: UUID | None = None,
    kind: CategoryKind = EXPENSE,
    name: str | None = "Pizza",
    position: int = 0,
    archived: bool = False,
) -> UpsertCategory:
    return UpsertCategory(uuid7(), category_id or uuid7(), parent, kind, name, position, archived)


def default(db: Session, user: User, key: str) -> Category:
    seed_default_categories(db, user)
    category = db.query(Category).filter_by(user_id=user.id, key=key).one()
    return category


def test_a_new_category_is_created_with_the_device_id(db: Session, user: User) -> None:
    mutation = upsert(name="  Pizza ")

    [result] = push(db, user, mutation)

    assert result.outcome is Outcome.APPLIED
    category = db.get_one(Category, mutation.category_id)
    assert (category.name, category.key, category.kind) == ("Pizza", None, EXPENSE)


def test_an_upsert_overwrites_the_whole_category(db: Session, user: User) -> None:
    eating_out = default(db, user, "eating_out")
    created = upsert()
    push(db, user, created)

    push(db, user, upsert(created.category_id, parent=eating_out.id, name="Pizzerie", position=3))

    category = db.get_one(Category, created.category_id)
    assert (category.parent_id, category.name, category.position) == (eating_out.id, "Pizzerie", 3)


def test_a_default_category_keeps_no_name_until_renamed(db: Session, user: User) -> None:
    groceries = default(db, user, "groceries")

    [kept] = push(db, user, upsert(groceries.id, name=None, position=5))
    [renamed] = push(db, user, upsert(groceries.id, name="Supermercato", position=5))

    assert (kept.outcome, renamed.outcome) == (Outcome.APPLIED, Outcome.APPLIED)
    assert (groceries.key, groceries.name) == ("groceries", "Supermercato")


def test_archiving_keeps_the_first_archive_time(db: Session, user: User) -> None:
    created = upsert()
    push(db, user, created)

    push(db, user, upsert(created.category_id, archived=True))
    archived_at = db.get_one(Category, created.category_id).archived_at
    push(db, user, upsert(created.category_id, archived=True))

    category = db.get_one(Category, created.category_id)
    assert archived_at == NOW
    assert category.archived_at == archived_at
    push(db, user, upsert(created.category_id, archived=False))
    assert category.archived_at is None


def test_the_same_upsert_twice_writes_once(db: Session, user: User) -> None:
    created = upsert()
    push(db, user, created)
    version = db.get_one(Category, created.category_id).version

    push(db, user, created)

    assert db.get_one(Category, created.category_id).version == version


@pytest.mark.parametrize(
    ("case", "rejection"),
    [
        ("no_name", Rejection.NAME_REQUIRED),
        ("kind_changed", Rejection.KIND_CHANGED),
        ("parent_of_other_kind", Rejection.KIND_MISMATCH_PARENT),
        ("under_a_subcategory", Rejection.TOO_DEEP),
        ("parent_with_children_moved_down", Rejection.TOO_DEEP),
        ("unknown_parent", Rejection.PARENT_NOT_FOUND),
    ],
)
def test_the_tree_rules_reject(db: Session, user: User, case: str, rejection: Rejection) -> None:
    transport = default(db, user, "transport")
    fuel = default(db, user, "fuel")
    salary = default(db, user, "salary")
    mutation = {
        "no_name": upsert(name=None),
        "kind_changed": upsert(transport.id, kind=INCOME, name=None),
        "parent_of_other_kind": upsert(parent=salary.id),
        "under_a_subcategory": upsert(parent=fuel.id),
        "parent_with_children_moved_down": upsert(transport.id, parent=salary.id, kind=EXPENSE),
        "unknown_parent": upsert(parent=uuid7()),
    }[case]

    [result] = push(db, user, mutation)

    assert (result.outcome, result.rejection) == (Outcome.REJECTED, rejection)


def test_another_users_category_cannot_be_written(db: Session, user: User) -> None:
    other = User(base_currency="EUR")
    db.add(other)
    db.flush()
    theirs = default(db, other, "groceries")

    [result] = push(db, user, upsert(theirs.id, name="Mia"))

    assert result.rejection is Rejection.NOT_FOUND
    assert theirs.name is None


def classify(
    movement_id: UUID, split_id: UUID, category_id: UUID | None, base: int = 1
) -> ReplaceSplits:
    draft = SplitDraft(
        split_id, Decimal("-1.20"), SplitKind.EXPENSE, ClassifiedBy.USER, category_id
    )
    return ReplaceSplits(uuid7(), movement_id, base, (draft,))


def test_a_split_gets_its_category(db: Session, user: User) -> None:
    movement = seed(db, user)
    eating_out = default(db, user, "eating_out")
    db.commit()

    [result] = push(db, user, classify(movement.id, movement.splits[0].id, eating_out.id))

    assert result.outcome is Outcome.APPLIED
    [split] = live_splits(db, movement)
    assert split.category_id == eating_out.id


def test_a_category_created_earlier_in_the_batch_can_be_used(db: Session, user: User) -> None:
    movement = seed(db, user)
    created = upsert()

    results = push(db, user, created, classify(movement.id, uuid7(), created.category_id))

    assert [r.outcome for r in results] == [Outcome.APPLIED, Outcome.APPLIED]


def test_an_unknown_category_on_a_split_is_rejected(db: Session, user: User) -> None:
    movement = seed(db, user)

    [result] = push(db, user, classify(movement.id, movement.splits[0].id, uuid7()))

    assert result.rejection is Rejection.CATEGORY_NOT_FOUND
    assert db.get_one(Split, movement.splits[0].id).kind is None


def test_changing_only_the_category_changes_the_block(db: Session, user: User) -> None:
    movement = seed(db, user)
    groceries = default(db, user, "groceries")
    eating_out = default(db, user, "eating_out")
    split_id = movement.splits[0].id
    db.commit()
    [first] = push(db, user, classify(movement.id, split_id, groceries.id))
    assert first.splits_version is not None
    db.commit()  # one version per transaction: the next push is a later write

    [second] = push(db, user, classify(movement.id, split_id, eating_out.id, first.splits_version))

    assert second.outcome is Outcome.APPLIED
    assert second.splits_version is not None
    assert second.splits_version > first.splits_version


def test_pull_brings_categories(db: Session, user: User) -> None:
    created = upsert()
    push(db, user, created)

    changes = pull_changes(db, user, since=0, limit=500)

    assert [c.id for c in changes.categories] == [created.category_id]
