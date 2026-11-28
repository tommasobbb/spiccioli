"""Pushing events: created on the device, last writer wins, archived or deleted."""

import datetime as dt
from uuid import UUID, uuid7

from sqlalchemy.orm import Session

from spiccioli.db.models import Event, Movement, User
from spiccioli.domain.movement import ClassifiedBy, SplitKind
from spiccioli.services.changes import pull_changes
from spiccioli.services.mutations import (
    DeleteEvent,
    Outcome,
    Rejection,
    ReplaceSplits,
    SplitDraft,
    UpsertEvent,
)
from tests.conftest import NOW
from tests.db.factories import seed
from tests.services.test_push import live_splits, push


def upsert(
    event_id: UUID | None = None,
    name: str = "Amsterdam",
    start: dt.date | None = None,
    end: dt.date | None = None,
    *,
    archived: bool = False,
) -> UpsertEvent:
    return UpsertEvent(uuid7(), event_id or uuid7(), name, start, end, archived)


def in_event(movement: Movement, event_id: UUID | None, kind: SplitKind) -> ReplaceSplits:
    split = movement.splits[0]
    draft = SplitDraft(split.id, split.amount, kind, ClassifiedBy.USER, event_id=event_id)
    return ReplaceSplits(uuid7(), movement.id, movement.version, (draft,))


def test_a_new_event_is_created_with_the_device_id_and_its_dates(db: Session, user: User) -> None:
    mutation = upsert(name=" Amsterdam ", start=dt.date(2026, 5, 1), end=dt.date(2026, 5, 4))

    [result] = push(db, user, mutation)

    assert result.outcome is Outcome.APPLIED
    event = db.get_one(Event, mutation.event_id)
    assert (event.name, event.start_date, event.end_date) == (
        "Amsterdam",
        dt.date(2026, 5, 1),
        dt.date(2026, 5, 4),
    )


def test_an_upsert_renames_and_clears_the_dates(db: Session, user: User) -> None:
    created = upsert(start=dt.date(2026, 5, 1))
    push(db, user, created)

    push(db, user, upsert(created.event_id, "Olanda"))

    event = db.get_one(Event, created.event_id)
    assert (event.name, event.start_date) == ("Olanda", None)


def test_an_event_is_archived_and_back(db: Session, user: User) -> None:
    created = upsert()
    push(db, user, created)

    push(db, user, upsert(created.event_id, archived=True))
    assert db.get_one(Event, created.event_id).archived_at == NOW

    push(db, user, upsert(created.event_id, archived=False))
    assert db.get_one(Event, created.event_id).archived_at is None


def test_an_event_needs_a_name(db: Session, user: User) -> None:
    [result] = push(db, user, upsert(name="  "))

    assert result.rejection is Rejection.NAME_REQUIRED


def test_an_event_that_ends_before_it_starts_is_rejected(db: Session, user: User) -> None:
    [result] = push(db, user, upsert(start=dt.date(2026, 5, 4), end=dt.date(2026, 5, 1)))

    assert result.rejection is Rejection.INVALID_DATES


def test_another_users_event_cannot_be_changed(db: Session, user: User) -> None:
    other = User(base_currency="EUR")
    db.add(other)
    db.flush()
    push(db, other, theirs := upsert(name="Parigi"))

    [result] = push(db, user, upsert(theirs.event_id, "Mio"))

    assert result.rejection is Rejection.NOT_FOUND
    assert db.get_one(Event, theirs.event_id).name == "Parigi"


def test_an_expense_goes_into_an_event(db: Session, user: User) -> None:
    movement = seed(db, user)
    created = upsert()

    results = push(db, user, created, in_event(movement, created.event_id, SplitKind.EXPENSE))

    assert [r.outcome for r in results] == [Outcome.APPLIED, Outcome.APPLIED]
    [split] = live_splits(db, movement)
    assert split.event_id == created.event_id


def test_a_split_with_an_unknown_event_is_rejected(db: Session, user: User) -> None:
    movement = seed(db, user)

    [result] = push(db, user, in_event(movement, uuid7(), SplitKind.EXPENSE))

    assert result.rejection is Rejection.EVENT_NOT_FOUND


def test_a_transfer_cannot_belong_to_an_event(db: Session, user: User) -> None:
    movement = seed(db, user)
    created = upsert()

    [_, result] = push(db, user, created, in_event(movement, created.event_id, SplitKind.TRANSFER))

    assert result.rejection is Rejection.EVENT_NOT_ON_THIS_KIND


def test_an_archived_event_stays_valid_on_the_splits_that_have_it(db: Session, user: User) -> None:
    movement = seed(db, user)
    created = upsert()
    push(db, user, created, in_event(movement, created.event_id, SplitKind.EXPENSE))
    push(db, user, upsert(created.event_id, archived=True))
    db.refresh(movement)

    [result] = push(db, user, in_event(movement, created.event_id, SplitKind.REFUND))

    assert result.outcome is Outcome.APPLIED


def delete(event_id: UUID) -> DeleteEvent:
    return DeleteEvent(uuid7(), event_id)


def test_a_deleted_event_leaves_its_splits_without_an_event(db: Session, user: User) -> None:
    movement = seed(db, user)
    created = upsert()
    push(db, user, created, in_event(movement, created.event_id, SplitKind.EXPENSE))

    [result] = push(db, user, delete(created.event_id))

    assert result.outcome is Outcome.APPLIED
    assert db.get_one(Event, created.event_id).deleted_at == NOW
    [split] = live_splits(db, movement)
    assert split.event_id is None


def test_the_devices_hear_about_the_event_and_the_split_it_left(db: Session, user: User) -> None:
    movement = seed(db, user)
    created = upsert()
    push(db, user, created, in_event(movement, created.event_id, SplitKind.EXPENSE))
    db.commit()  # one version per transaction: the delete must come in a later one
    before = pull_changes(db, user, since=0, limit=500).until

    push(db, user, delete(created.event_id))
    db.commit()

    changes = pull_changes(db, user, since=before, limit=500)
    assert [e.id for e in changes.events if e.deleted_at is not None] == [created.event_id]
    assert [m.id for m in changes.movements] == [movement.id]


def test_deleting_an_event_twice_is_fine(db: Session, user: User) -> None:
    created = upsert()
    push(db, user, created, delete(created.event_id))

    [result] = push(db, user, delete(created.event_id))

    assert result.outcome is Outcome.APPLIED


def test_another_users_event_cannot_be_deleted(db: Session, user: User) -> None:
    other = User(base_currency="EUR")
    db.add(other)
    db.flush()
    push(db, other, theirs := upsert())

    [result] = push(db, user, delete(theirs.event_id))

    assert result.rejection is Rejection.NOT_FOUND
    assert db.get_one(Event, theirs.event_id).deleted_at is None


def test_a_deleted_event_cannot_be_put_on_a_split(db: Session, user: User) -> None:
    movement = seed(db, user)
    created = upsert()
    push(db, user, created, delete(created.event_id))
    db.refresh(movement)

    [result] = push(db, user, in_event(movement, created.event_id, SplitKind.EXPENSE))

    assert result.rejection is Rejection.EVENT_NOT_FOUND


def test_an_edit_made_after_the_delete_in_the_same_batch_is_not_a_conflict(
    db: Session, user: User
) -> None:
    movement = seed(db, user)
    created = upsert()
    push(db, user, created, in_event(movement, created.event_id, SplitKind.EXPENSE))
    db.commit()
    db.refresh(movement)

    # Built on the block the device had before the delete reached the server.
    _, edit = push(db, user, delete(created.event_id), in_event(movement, None, SplitKind.REFUND))

    assert edit.outcome is Outcome.APPLIED
    [split] = live_splits(db, movement)
    assert (split.kind, split.event_id) == (SplitKind.REFUND, None)
