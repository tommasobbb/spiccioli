"""Pushing preferences: one row per user, made by the server, one mutation per field."""

import datetime as dt
from uuid import uuid7

from sqlalchemy import select
from sqlalchemy.orm import Session

from spiccioli.db.models import Preferences, User
from spiccioli.services.changes import pull_changes
from spiccioli.services.mutations import Outcome, SetTrackingStart
from tests.db.factories import seed
from tests.services.test_push import push

DECEMBER = dt.date(2026, 12, 1)


def set_start(day: dt.date | None) -> SetTrackingStart:
    return SetTrackingStart(uuid7(), day)


def all_preferences(db: Session) -> list[Preferences]:
    return list(db.scalars(select(Preferences)))


def test_the_first_tracking_start_creates_my_preferences(db: Session, user: User) -> None:
    [result] = push(db, user, set_start(DECEMBER))

    assert result.outcome is Outcome.APPLIED
    [preferences] = all_preferences(db)
    assert (preferences.user_id, preferences.tracking_start) == (user.id, DECEMBER)


def test_a_later_tracking_start_replaces_it_in_the_same_row(db: Session, user: User) -> None:
    push(db, user, set_start(DECEMBER))

    push(db, user, set_start(dt.date(2026, 11, 15)))

    assert [p.tracking_start for p in all_preferences(db)] == [dt.date(2026, 11, 15)]


def test_no_day_means_tracking_everything(db: Session, user: User) -> None:
    push(db, user, set_start(DECEMBER))

    push(db, user, set_start(None))

    assert [p.tracking_start for p in all_preferences(db)] == [None]


def test_the_same_day_again_writes_no_new_version(db: Session, user: User) -> None:
    push(db, user, set_start(DECEMBER))
    db.commit()
    version = all_preferences(db)[0].version

    push(db, user, set_start(DECEMBER))
    db.commit()

    assert all_preferences(db)[0].version == version


def test_each_user_has_their_own_preferences(db: Session, user: User) -> None:
    other = User(base_currency="EUR")
    db.add(other)
    db.flush()
    push(db, other, set_start(DECEMBER))

    push(db, user, set_start(None))

    by_user = {p.user_id: p.tracking_start for p in all_preferences(db)}
    assert by_user == {other.id: DECEMBER, user.id: None}


def test_preferences_reach_the_devices_and_old_movements_still_do(db: Session, user: User) -> None:
    november = seed(db, user)  # paid before the start: meaning, the server keeps the fact
    push(db, user, set_start(DECEMBER))

    changes = pull_changes(db, user, since=0, limit=500)

    assert changes.preferences is not None
    assert changes.preferences.tracking_start == DECEMBER
    assert [m.id for m in changes.movements] == [november.id]
