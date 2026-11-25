"""Accrual: the months a split counts in, when not only the month of its payment.

The yearly car tax is paid in one day of March but counts on twelve months in the statistics,
March to February. The period may start before or after the payment. How the amount is spread
over the months is the Core's (statistics are meaning); the server only keeps the shape right.
"""

import datetime as dt
from dataclasses import dataclass
from enum import StrEnum

from spiccioli.domain.movement import SplitKind

MIN_MONTHS = 2  # one month is no accrual: the split counts in the month of its payment
MAX_MONTHS = 24

# What the statistics spread: spending, income, and a refund that pays back nothing yet.
ACCRUAL_KINDS = frozenset({SplitKind.EXPENSE, SplitKind.INCOME, SplitKind.REFUND})


@dataclass(frozen=True, slots=True)
class Accrual:
    start: dt.date  # the first day of the first month
    months: int


class AccrualProblem(StrEnum):
    """Why a split's accrual cannot be right."""

    NOT_ON_THIS_KIND = "accrual_not_on_this_kind"  # a transfer, or not classified yet
    BAD_ACCRUAL = "bad_accrual"  # not from the first of a month, or too few or too many months


def check_accrual(kind: SplitKind | None, accrual: Accrual) -> AccrualProblem | None:
    """The problem with the accrual of a split of `kind`, if any."""
    if kind not in ACCRUAL_KINDS:
        return AccrualProblem.NOT_ON_THIS_KIND
    if accrual.start.day != 1 or not MIN_MONTHS <= accrual.months <= MAX_MONTHS:
        return AccrualProblem.BAD_ACCRUAL
    return None
