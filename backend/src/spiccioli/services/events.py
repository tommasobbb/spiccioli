"""Events: a trip or a project that pieces of spending belong to. The device creates them.
Archiving hides an event from new spending; deleting it also takes it off every split."""

import datetime as dt
from collections.abc import Collection
from uuid import UUID

from sqlalchemy import select
from sqlalchemy.orm import Session

from spiccioli.db.models import Event, Split, User
from spiccioli.domain.categories import clean_name
from spiccioli.services.mutations import DeleteEvent, MutationResult, Rejection, UpsertEvent


def upsert_event(
    session: Session, user: User, mutation: UpsertEvent, *, now: dt.datetime
) -> MutationResult:
    event = session.get(Event, mutation.event_id)
    if event is not None and (event.user_id != user.id or event.deleted_at is not None):
        return MutationResult.rejected(mutation.id, Rejection.NOT_FOUND)
    name = clean_name(mutation.name)
    if name is None:
        return MutationResult.rejected(mutation.id, Rejection.NAME_REQUIRED)
    start, end = mutation.start_date, mutation.end_date
    if start is not None and end is not None and end < start:
        return MutationResult.rejected(mutation.id, Rejection.INVALID_DATES)
    if event is None:
        event = Event(id=mutation.event_id, user_id=user.id, name=name)
        session.add(event)
    event.name = name
    event.start_date = start
    event.end_date = end
    if not mutation.archived:
        event.archived_at = None
    elif event.archived_at is None:
        event.archived_at = now
    session.flush()  # a split later in the batch may name it
    return MutationResult.applied(mutation.id)


def delete_event(
    session: Session, user: User, mutation: DeleteEvent, *, now: dt.datetime
) -> MutationResult:
    """Deleting twice is fine: the event is gone either way. The splits that had it lose it in
    the same transaction, so no device can be left with a split pointing at a deleted event."""
    event = session.get(Event, mutation.event_id)
    if event is None or event.user_id != user.id:
        return MutationResult.rejected(mutation.id, Rejection.NOT_FOUND)
    if event.deleted_at is None:
        event.deleted_at = now
    # One by one, not a bulk UPDATE: the flush listener must stamp each split and its movement
    # with a new version, or the devices would never download the change.
    for split in session.scalars(
        select(Split).where(
            Split.user_id == user.id, Split.event_id == event.id, Split.deleted_at.is_(None)
        )
    ):
        split.event_id = None
    return MutationResult.applied(mutation.id)


def movements_with_event(session: Session, user: User, event_id: UUID) -> list[UUID]:
    """The movements with a live split in `event_id`."""
    return list(
        session.scalars(
            select(Split.movement_id)
            .where(Split.user_id == user.id, Split.event_id == event_id, Split.deleted_at.is_(None))
            .distinct()
        )
    )


def live_event_ids(session: Session, user: User, ids: Collection[UUID]) -> set[UUID]:
    """Which of `ids` are events of mine that are still there. Archived ones count: a split
    that already has one keeps it, and an edit of that block must not be refused for it."""
    if not ids:
        return set()
    return set(
        session.scalars(
            select(Event.id).where(
                Event.id.in_(ids), Event.user_id == user.id, Event.deleted_at.is_(None)
            )
        )
    )
