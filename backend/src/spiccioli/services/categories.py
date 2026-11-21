"""Categories on the server: only the starting set. Devices edit them through /v1/changes."""

from collections import Counter
from uuid import UUID

from sqlalchemy import select
from sqlalchemy.orm import Session

from spiccioli.db.models import Category, User
from spiccioli.domain.categories import DEFAULT_CATEGORIES


def seed_default_categories(session: Session, user: User) -> int:
    """Create the default categories the user does not have yet, matched by key: archived or
    deleted ones count as had, so nothing comes back. Returns how many were created."""
    existing: dict[str, UUID] = {
        key: id_
        for key, id_ in session.execute(
            select(Category.key, Category.id).where(
                Category.user_id == user.id, Category.key.is_not(None)
            )
        )
        if key is not None
    }
    positions: Counter[str | None] = Counter()
    created = 0
    for default in DEFAULT_CATEGORIES:
        position = positions[default.parent]
        positions[default.parent] += 1
        if default.key in existing:
            continue
        category = Category(
            user_id=user.id,
            parent_id=existing[default.parent] if default.parent else None,
            kind=default.kind,
            key=default.key,
            name=None,
            position=position,
        )
        session.add(category)
        session.flush()  # the id, for its children
        existing[default.key] = category.id
        created += 1
    return created
