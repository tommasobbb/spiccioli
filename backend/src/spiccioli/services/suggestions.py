"""My answers to the device's suggestions (rule 7): a "no" is kept, a "yes" to a transfer links
its two halves, and unlinking takes that "yes" back. Suggestions themselves are computed on the
device (the Core), never here.

A "yes" to a merge is a `MergeMovements` (merge.py). Linking two halves writes only
`transfer_with`, which says which facts belong together; what the halves mean (transfer
splits) the device sends as usual, with `ReplaceSplits`.
"""

import contextlib
import datetime as dt
from uuid import UUID

from sqlalchemy import select
from sqlalchemy.orm import Session

from spiccioli.db.models import DismissedSuggestion, Event, Movement, Split, User
from spiccioli.domain.movement import Origin
from spiccioli.domain.rates import MissingRateError
from spiccioli.domain.suggestions import could_be_halves, in_order
from spiccioli.services.halves import half_base_amount, mirror_linked, receives_from
from spiccioli.services.mutations import (
    DismissSuggestion,
    LinkTransfer,
    MutationResult,
    Rejection,
    UnlinkTransfer,
)


def dismiss_suggestion(
    session: Session, user: User, mutation: DismissSuggestion, *, now: dt.datetime
) -> MutationResult:
    if not in_order(mutation.a, mutation.b):
        return MutationResult.rejected(mutation.id, Rejection.BAD_PAIR)
    if not (_is_mine(session, user, mutation.a) and _is_mine(session, user, mutation.b)):
        return MutationResult.rejected(mutation.id, Rejection.NOT_FOUND)
    same_key = session.scalars(
        select(DismissedSuggestion).where(
            DismissedSuggestion.user_id == user.id,
            DismissedSuggestion.kind == mutation.kind,
            DismissedSuggestion.a == mutation.a,
            DismissedSuggestion.b == mutation.b,
        )
    ).first()
    if same_key is not None:  # sent twice, or dismissed on the other device too
        return MutationResult.applied(mutation.id)
    if session.get(DismissedSuggestion, mutation.suggestion_id) is not None:
        return MutationResult.rejected(mutation.id, Rejection.BAD_PAIR)  # that id is another pair
    session.add(
        DismissedSuggestion(
            id=mutation.suggestion_id,
            user_id=user.id,
            kind=mutation.kind,
            a=mutation.a,
            b=mutation.b,
        )
    )
    return MutationResult.applied(mutation.id)


def link_transfer(
    session: Session, user: User, mutation: LinkTransfer, *, now: dt.datetime
) -> MutationResult:
    a, b = session.get(Movement, mutation.a), session.get(Movement, mutation.b)
    if a is None or b is None or not all(_live(m, user) for m in (a, b)):
        return MutationResult.rejected(mutation.id, Rejection.NOT_FOUND)
    if a.transfer_with == b.id and b.transfer_with == a.id:
        return MutationResult.applied(mutation.id)
    if (
        a.id == b.id
        or a.account_id == b.account_id
        or Origin.GENERATED in (a.origin, b.origin)
        or not could_be_halves(a.amount, b.amount)
    ):
        return MutationResult.rejected(mutation.id, Rejection.NOT_LINKABLE)
    if a.transfer_with is not None or b.transfer_with is not None:
        return MutationResult.rejected(mutation.id, Rejection.ALREADY_LINKED)
    a.transfer_with = b.id
    b.transfer_with = a.id
    mirror_linked(session, user.base_currency, a)  # between currencies: what it cost
    return MutationResult.applied(mutation.id)


def unlink_transfer(
    session: Session, user: User, mutation: UnlinkTransfer, *, now: dt.datetime
) -> MutationResult:
    """Each stops pointing to the other. A link to a third movement is not theirs to undo, and
    "not linked" is already the final value when they don't point to each other (sent twice)."""
    a, b = session.get(Movement, mutation.a), session.get(Movement, mutation.b)
    if a is None or b is None or not all(_live(m, user) for m in (a, b)):
        return MutationResult.rejected(mutation.id, Rejection.NOT_FOUND)
    if Origin.GENERATED in (a.origin, b.origin):  # it follows the split it mirrors
        return MutationResult.rejected(mutation.id, Rejection.GENERATED)
    if a.transfer_with == b.id and b.transfer_with == a.id:
        _value_alone(session, user, a, b)
    if a.transfer_with == b.id:
        a.transfer_with = None
    if b.transfer_with == a.id:
        b.transfer_with = None
    return MutationResult.applied(mutation.id)


def _value_alone(session: Session, user: User, a: Movement, b: Movement) -> None:
    """The half that took its value from the other one is worth the ECB rate of its day again.
    Without a rate (never expected: it had one when it arrived) it keeps the value it has."""
    for receiving, sending in ((a, b), (b, a)):
        if receives_from(receiving, sending):
            with contextlib.suppress(MissingRateError):
                receiving.base_amount = half_base_amount(
                    session, user.base_currency, receiving, None
                )


def _live(movement: Movement, user: User) -> bool:
    return movement.user_id == user.id and movement.deleted_at is None


def _is_mine(session: Session, user: User, thing_id: UUID) -> bool:
    """A movement, a split or an event of mine, deleted or not (a merge deletes one of the two)."""
    found = session.scalars(
        select(Movement.id)
        .where(Movement.user_id == user.id, Movement.id == thing_id)
        .union(
            select(Split.id).where(Split.user_id == user.id, Split.id == thing_id),
            select(Event.id).where(Event.user_id == user.id, Event.id == thing_id),
        )
    ).first()
    return found is not None
