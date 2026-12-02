"""My preferences: one synced row per user, made here the first time a device sets one."""

from sqlalchemy import select
from sqlalchemy.orm import Session

from spiccioli.db.models import Preferences, User
from spiccioli.services.mutations import MutationResult, SetHomeCards, SetTrackingStart


def set_tracking_start(session: Session, user: User, mutation: SetTrackingStart) -> MutationResult:
    preferences = _preferences(session, user)
    if preferences.tracking_start != mutation.tracking_start:  # same day: no new version
        preferences.tracking_start = mutation.tracking_start
    return MutationResult.applied(mutation.id)


def set_home_cards(session: Session, user: User, mutation: SetHomeCards) -> MutationResult:
    preferences = _preferences(session, user)
    if preferences.home_cards != mutation.home_cards:  # same cards: no new version
        preferences.home_cards = mutation.home_cards
    return MutationResult.applied(mutation.id)


def _preferences(session: Session, user: User) -> Preferences:
    # One row per user: two devices setting their first preference would both create it.
    session.execute(select(User.id).where(User.id == user.id).with_for_update())
    preferences = session.scalars(
        select(Preferences).where(Preferences.user_id == user.id)
    ).one_or_none()
    if preferences is None:
        preferences = Preferences(user_id=user.id)
        session.add(preferences)
    return preferences
