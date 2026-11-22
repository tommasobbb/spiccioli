"""Merging two movements that are the same payment (data model, rule 6; case 4).

The device decides that two movements are one (Level 2 runs in the Core) and only marks it.
The server writes the facts, because only it writes facts: the source row goes to the survivor
together with its facts, the facts I had typed are kept on the survivor (`manual_facts`) so the
two can be split again one day, and whatever pointed to the merged movement points to the
survivor. A settlement arriving during the merge is not lost: ingest finds the movement through
its source record, which is now the survivor's.

Only a movement I typed (no source record) and one from a source merge here: two from the same
source never do (rule 9).
"""

import datetime as dt
from typing import Any

from sqlalchemy import select, update
from sqlalchemy.orm import Session

from spiccioli.db.models import Movement, Split, User
from spiccioli.domain.movement import Origin
from spiccioli.services.mutations import MergeMovements, MutationResult, Rejection

# The facts that travel with the source row.
_FACTS = (
    "source_record_id",
    "date",
    "booking_date",
    "amount",
    "currency",
    "original_amount",
    "original_currency",
    "base_amount",
    "counterparty",
    "description",
    "status",
)


def merge_movements(
    session: Session, user: User, mutation: MergeMovements, *, now: dt.datetime
) -> MutationResult:
    survivor = session.get(Movement, mutation.survivor_id)
    merged = session.get(Movement, mutation.merged_id)
    if survivor is None or merged is None or {survivor.user_id, merged.user_id} != {user.id}:
        return MutationResult.rejected(mutation.id, Rejection.NOT_FOUND)
    if merged.merged_into == survivor.id:  # e.g. a batch sent twice
        return MutationResult.applied(mutation.id)
    if survivor.deleted_at is not None or merged.deleted_at is not None:
        return MutationResult.rejected(mutation.id, Rejection.NOT_FOUND)
    if not _mergeable(survivor, merged):
        return MutationResult.rejected(mutation.id, Rejection.NOT_MERGEABLE)

    if survivor.source_record_id is None:  # I typed it first: the source's facts move over
        survivor.manual_facts = _manual_facts(survivor)
        for name in _FACTS:
            setattr(survivor, name, getattr(merged, name))
        merged.source_record_id = None
    merged.merged_into = survivor.id
    merged.deleted_at = now
    for split in session.scalars(
        select(Split).where(Split.movement_id == merged.id, Split.deleted_at.is_(None))
    ):
        split.deleted_at = now
    session.execute(
        update(Movement)
        .where(Movement.user_id == user.id, Movement.transfer_with == merged.id)
        .values(transfer_with=survivor.id)
        .execution_options(synchronize_session="fetch")
    )
    if survivor.transfer_with is None:
        survivor.transfer_with = merged.transfer_with
    return MutationResult.applied(mutation.id)


def _mergeable(survivor: Movement, merged: Movement) -> bool:
    """Same account, the smaller id survives (every device picks the same), and exactly one
    of the two comes from a source while the other is one I typed."""
    if survivor.id == merged.id or survivor.account_id != merged.account_id:
        return False
    if survivor.id.int > merged.id.int:
        return False
    with_source = [m for m in (survivor, merged) if m.source_record_id is not None]
    typed = [m for m in (survivor, merged) if m.source_record_id is None]
    return len(with_source) == 1 and len(typed) == 1 and typed[0].origin is Origin.MANUAL


def _manual_facts(movement: Movement) -> dict[str, Any]:
    return {
        "date": movement.date.isoformat(),
        "booking_date": movement.booking_date.isoformat() if movement.booking_date else None,
        "amount": str(movement.amount),
        "currency": movement.currency,
        "counterparty": movement.counterparty,
        "description": movement.description,
    }
