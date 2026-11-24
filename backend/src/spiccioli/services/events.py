"""Events: a trip or a project that pieces of spending belong to. The device creates them."""

import datetime as dt
from collections.abc import Collection
from uuid import UUID

from sqlalchemy import select
from sqlalchemy.orm import Session

from spiccioli.db.models import Event, User
from spiccioli.domain.categories import clean_name
from spiccioli.services.mutations import MutationResult, Rejection, UpsertEvent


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
