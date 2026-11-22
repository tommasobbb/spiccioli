"""Pushing people: free names, created on the device, last writer wins."""

from uuid import UUID, uuid7

from sqlalchemy.orm import Session

from spiccioli.db.models import Person, User
from spiccioli.services.changes import pull_changes
from spiccioli.services.mutations import Outcome, Rejection, UpsertPerson
from tests.services.test_push import push


def upsert(person_id: UUID | None = None, name: str = "Marco") -> UpsertPerson:
    return UpsertPerson(uuid7(), person_id or uuid7(), name)


def test_a_new_person_is_created_with_the_device_id_and_a_trimmed_name(
    db: Session, user: User
) -> None:
    mutation = upsert(name="  Marco ")

    [result] = push(db, user, mutation)

    assert result.outcome is Outcome.APPLIED
    assert db.get_one(Person, mutation.person_id).name == "Marco"


def test_an_upsert_renames_a_person(db: Session, user: User) -> None:
    created = upsert()
    push(db, user, created)

    push(db, user, upsert(created.person_id, "Marco Rossi"))

    assert db.get_one(Person, created.person_id).name == "Marco Rossi"


def test_a_person_needs_a_name(db: Session, user: User) -> None:
    [result] = push(db, user, upsert(name="   "))

    assert result.rejection is Rejection.NAME_REQUIRED


def test_two_people_may_share_a_name(db: Session, user: User) -> None:
    results = push(db, user, upsert(name="Marco"), upsert(name="Marco"))

    assert [r.outcome for r in results] == [Outcome.APPLIED, Outcome.APPLIED]


def test_another_users_person_cannot_be_renamed(db: Session, user: User) -> None:
    other = User(base_currency="EUR")
    db.add(other)
    db.flush()
    push(db, other, theirs := upsert(name="Luca"))

    [result] = push(db, user, upsert(theirs.person_id, "Mio"))

    assert result.rejection is Rejection.NOT_FOUND
    assert db.get_one(Person, theirs.person_id).name == "Luca"


def test_people_reach_the_devices(db: Session, user: User) -> None:
    created = upsert()
    push(db, user, created)

    changes = pull_changes(db, user, since=0, limit=500)

    assert [(p.id, p.name) for p in changes.people] == [(created.person_id, "Marco")]
