"""Movements (facts on an account) and splits (what they mean to me)."""

from enum import StrEnum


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
