"""Pending rows: matching them to their booked version, and dropping the stale ones.

When the booked row carries the same provider id as the pending one, the match is
certain and handled by identity. These rules cover the rest: a booked row whose key
differs from the pending one it settles.
"""

from collections.abc import Sequence
from dataclasses import dataclass
from datetime import date, datetime, timedelta
from uuid import UUID

from spiccioli.domain.bank_row import BankRow
from spiccioli.domain.money import Money

MATCH_MAX_DAYS = 5
STALE_AFTER = timedelta(days=4)


@dataclass(frozen=True, slots=True)
class PendingMovement:
    id: UUID
    amount: Money
    date: date


def match_pending(booked: BankRow, pending: Sequence[PendingMovement]) -> UUID | None:
    """The pending movement this booked row settles, only when there is exactly one.

    Same amount and dates close together. With zero or several candidates we don't
    guess: a new movement is created and the device proposes the merge.
    """
    candidates = [
        movement
        for movement in pending
        if movement.amount == booked.amount
        and abs((movement.date - booked.date).days) <= MATCH_MAX_DAYS
    ]
    return candidates[0].id if len(candidates) == 1 else None


def is_stale(last_seen_at: datetime, now: datetime) -> bool:
    """A pending row the bank stopped sending a few days ago (e.g. a cancelled hold)."""
    return now - last_seen_at > STALE_AFTER
