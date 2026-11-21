"""The default set: created by the server when the user is born, once."""

from sqlalchemy import select
from sqlalchemy.orm import Session

from spiccioli.db.models import Category, User
from spiccioli.domain.categories import DEFAULT_CATEGORIES
from spiccioli.services.categories import seed_default_categories
from spiccioli.services.users import get_or_create_dev_user
from tests.conftest import NOW


def categories(db: Session, user: User) -> dict[str, Category]:
    return {
        c.key: c
        for c in db.scalars(select(Category).where(Category.user_id == user.id))
        if c.key is not None
    }


def test_seeding_creates_the_default_tree(db: Session, user: User) -> None:
    created = seed_default_categories(db, user)

    by_key = categories(db, user)
    assert created == len(DEFAULT_CATEGORIES) == len(by_key)
    assert by_key["groceries"].parent_id is None
    assert by_key["fuel"].parent_id == by_key["transport"].id
    assert [by_key[k].position for k in ("fuel", "public_transport", "car")] == [0, 1, 2]
    assert all(c.name is None and c.version > 0 for c in by_key.values())


def test_seeding_twice_creates_nothing(db: Session, user: User) -> None:
    seed_default_categories(db, user)

    assert seed_default_categories(db, user) == 0


def test_archived_or_deleted_defaults_do_not_come_back(db: Session, user: User) -> None:
    seed_default_categories(db, user)
    by_key = categories(db, user)
    by_key["gifts"].archived_at = NOW
    by_key["education"].deleted_at = NOW
    db.flush()

    assert seed_default_categories(db, user) == 0


def test_the_development_user_is_born_with_the_default_set(db: Session) -> None:
    user = get_or_create_dev_user(db)

    assert len(categories(db, user)) == len(DEFAULT_CATEGORIES)
