"""Stamp every write to a synced row with the owner's next version.

Devices download "the changes after version X" (decision log: never by modification time).
For that to be safe, versions must become visible in the order they were handed out, or a
device could see version 11, move its bookmark past it, and miss 10 committing later. So a
version is taken with `UPDATE users SET change_seq = change_seq + 1 ... RETURNING`: the row
lock on the user queues every other writer for that user until this transaction ends, and
versions commit in order.

One version per user per transaction: a movement and its splits written together share it.
A split never travels alone (splits sync as one block with their movement), so writing a split
also stamps its movement; a refund's allocations and an advance's debtors travel inside their
split, so writing one stamps that split (and so its movement). The listener runs on every flush,
so no service can forget it.
"""

from uuid import UUID

from sqlalchemy import event, update
from sqlalchemy.orm import Session, SessionTransaction, UOWTransaction

from spiccioli.db.base import SyncedMixin
from spiccioli.db.models import AdvanceDebtor, Movement, RefundAllocation, Split, User

_VERSIONS_KEY = "spiccioli.versions"


class SyncedRowDeletedError(RuntimeError):
    """A synced row was hard-deleted: devices would never hear about it. Set `deleted_at`."""


def next_version(session: Session, user_id: UUID) -> int:
    """This transaction's version for `user_id`. Locks the user's row until commit/rollback."""
    connection = session.connection()  # begins the transaction if needed
    root = session.get_transaction()
    # session.info outlives transactions: remember which transaction the versions belong to.
    cached: tuple[SessionTransaction | None, dict[UUID, int]] = session.info.get(
        _VERSIONS_KEY, (None, {})
    )
    if cached[0] is not root:
        cached = (root, {})
        session.info[_VERSIONS_KEY] = cached
    versions = cached[1]
    if user_id not in versions:
        version = connection.scalar(
            update(User)
            .where(User.id == user_id)
            .values(change_seq=User.change_seq + 1)
            .returning(User.change_seq)
        )
        if version is None:
            raise LookupError("synced row for a user that does not exist")
        versions[user_id] = version
    return versions[user_id]


@event.listens_for(Session, "before_flush")
def _stamp_versions(session: Session, _context: UOWTransaction, _instances: object) -> None:
    for obj in session.deleted:
        if isinstance(obj, SyncedMixin):
            raise SyncedRowDeletedError(type(obj).__name__)

    changed = [
        obj
        for obj in (*session.new, *session.dirty)
        if isinstance(obj, SyncedMixin)
        and (obj in session.new or session.is_modified(obj, include_collections=False))
    ]
    for obj in changed:
        obj.version = next_version(session, obj.user_id)

    splits = {obj.id: obj for obj in changed if isinstance(obj, Split)}
    for child in changed:
        match child:
            case RefundAllocation():
                parent = child.refund_split or session.get_one(Split, child.refund_split_id)
            case AdvanceDebtor():
                parent = child.split or session.get_one(Split, child.split_id)
            case _:
                continue
        if parent.id not in splits:
            parent.version = next_version(session, parent.user_id)
            splits[parent.id] = parent

    stamped = {obj.id for obj in changed if isinstance(obj, Movement)}
    for split in splits.values():
        movement = split.movement or session.get_one(Movement, split.movement_id)
        if movement.id not in stamped:
            movement.version = next_version(session, movement.user_id)
            stamped.add(movement.id)
