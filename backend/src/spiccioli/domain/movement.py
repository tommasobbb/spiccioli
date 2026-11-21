"""Movements (facts on an account) and splits (what they mean to me)."""

from collections.abc import Sequence
from enum import StrEnum

from spiccioli.domain.errors import SplitsDoNotAddUpError
from spiccioli.domain.money import Money


class MovementStatus(StrEnum):
    PENDING = "pending"
    BOOKED = "booked"


class Origin(StrEnum):
    """How a movement was born. Never changes, not even after reconciliation."""

    SOURCE = "source"
    MANUAL = "manual"
    GENERATED = "generated"


class Review(StrEnum):
    NEW = "new"  # da vedere
    SEEN = "seen"  # visto
    NEEDS_REVIEW = "needs_review"  # da rivedere


class SplitKind(StrEnum):
    EXPENSE = "expense"
    INCOME = "income"
    TRANSFER = "transfer"
    REFUND = "refund"


class ClassifiedBy(StrEnum):
    AUTO = "auto"
    USER = "user"


def check_splits_add_up(amount: Money, splits: Sequence[Money]) -> None:
    """Rule 1: at least one split, all in the movement's currency, adding up to its amount.

    Raises SplitsDoNotAddUpError (or CurrencyMismatchError for a split in another currency).
    """
    if not splits:
        raise SplitsDoNotAddUpError("a movement has at least one split")
    total = splits[0]
    for split in splits[1:]:
        total += split  # Money refuses to add different currencies
    if total.currency != amount.currency or total.amount != amount.amount:
        raise SplitsDoNotAddUpError("the splits do not add up to the movement amount")
