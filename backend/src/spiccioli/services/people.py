"""People: free names for who owes me money or pays a refund back. The device creates them."""

from collections.abc import Collection
from uuid import UUID

from sqlalchemy import select
from sqlalchemy.orm import Session

from spiccioli.db.models import Person, User
from spiccioli.domain.categories import clean_name
from spiccioli.services.mutations import MutationResult, Rejection, UpsertPerson


def upsert_person(session: Session, user: User, mutation: UpsertPerson) -> MutationResult:
    person = session.get(Person, mutation.person_id)
    if person is not None and (person.user_id != user.id or person.deleted_at is not None):
        return MutationResult.rejected(mutation.id, Rejection.NOT_FOUND)
    name = clean_name(mutation.name)
    if name is None:
        return MutationResult.rejected(mutation.id, Rejection.NAME_REQUIRED)
    if person is None:
        person = Person(id=mutation.person_id, user_id=user.id, name=name)
        session.add(person)
    person.name = name
    session.flush()  # a split later in the batch may name them
    return MutationResult.applied(mutation.id)


def live_person_ids(session: Session, user: User, ids: Collection[UUID]) -> set[UUID]:
    """Which of `ids` are people of mine that are still there."""
    if not ids:
        return set()
    return set(
        session.scalars(
            select(Person.id).where(
                Person.id.in_(ids), Person.user_id == user.id, Person.deleted_at.is_(None)
            )
        )
    )
