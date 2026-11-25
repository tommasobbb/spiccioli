"""Suggestions and my answers (rule 7).

The device computes suggestions every time ("these two are the same payment", "these two are
the halves of one transfer", "this expense belongs to that trip", "these payments abroad are a
trip"); only my answers are kept. A "no" is a `DismissedSuggestion`: its kind and the two things
the app wanted to link, smaller id first, so the same "no" has the same key on every device and
the suggestion never comes back, on the iPhone or on the Mac. A "no" to a trip is one row per
two consecutive payments of the group: "these two are not the same trip".
"""

from decimal import Decimal
from enum import StrEnum
from uuid import UUID


class SuggestionKind(StrEnum):
    MERGE = "merge"  # two movements that are the same payment
    REFUND = "refund"  # a refund and the expense it pays back (comes with advances)
    TRANSFER = "transfer"  # two movements that are the halves of one transfer
    EVENT = "event"  # an expense paid in an event's days, and that event
    FUNDING = "funding"  # a card payment that topped up a wallet, and the wallet's payment (PayPal)
    TRIP = "trip"  # two payments in another currency, consecutive in a trip the device proposed


def in_order(a: UUID, b: UUID) -> bool:
    """A pair is written smaller id first (the same order devices use)."""
    return a.int < b.int


def could_be_halves(a_amount: Decimal, b_amount: Decimal) -> bool:
    """Money leaves one account and enters the other. Amounts may differ (another currency)."""
    return a_amount * b_amount < 0
