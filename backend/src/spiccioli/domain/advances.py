"""Advances (anticipi) and refunds matched to expenses (abbinamenti), as far as the server cares.

I paid a 100 € dinner for four: the expense split carries an `Advance` that says what I said
("divided by 4", "my part is 25 €", "I don't know yet"), never the expected amount, so a tip or
the bank settling a different amount keeps it right. A refund split says which expenses it pays
back (`RefundAllocation`, in the base currency). What all this means (my share, settled or not,
the month it counts in) the Core computes on the device (rule 5, rule 8): the server checks only
the shape and that the expenses pointed to are mine.
"""

import datetime as dt
from collections.abc import Sequence
from dataclasses import dataclass
from decimal import Decimal
from enum import StrEnum
from uuid import UUID

from spiccioli.domain.movement import SplitKind


class AdvanceMode(StrEnum):
    EQUAL_SPLIT = "equal_split"  # divided by `parts`, me included
    MY_PART = "my_part"  # my part is `my_part`, the rest comes back
    UNKNOWN = "unknown"  # I paid for others, how much comes back I'll know later


@dataclass(frozen=True, slots=True)
class Advance:
    """What I said about an expense I paid for others too. `my_part` is positive, in the base
    currency. `closed_on` is set only when I close it by hand ("the rest is mine")."""

    mode: AdvanceMode
    parts: int | None = None
    my_part: Decimal | None = None
    closed_on: dt.date | None = None


class AdvanceProblem(StrEnum):
    """Why an advance cannot be on a split. Same values as the push rejections."""

    NOT_ON_EXPENSE = "advance_not_on_expense"
    BAD_ADVANCE = "bad_advance"  # parts without "divided by", a part below zero...


def check_advance(kind: SplitKind | None, advance: Advance) -> AdvanceProblem | None:
    """The problem with `advance` on a split of `kind`, if any."""
    if kind is not SplitKind.EXPENSE:
        return AdvanceProblem.NOT_ON_EXPENSE
    match advance.mode:
        case AdvanceMode.EQUAL_SPLIT:
            fits = advance.parts is not None and advance.parts >= 2 and advance.my_part is None
        case AdvanceMode.MY_PART:
            fits = advance.parts is None and advance.my_part is not None and advance.my_part >= 0
        case AdvanceMode.UNKNOWN:
            fits = advance.parts is None and advance.my_part is None
    return None if fits else AdvanceProblem.BAD_ADVANCE


@dataclass(frozen=True, slots=True)
class Allocation:
    """How much of a refund pays back one expense split: positive, in the base currency."""

    expense_split_id: UUID
    amount: Decimal


class AllocationProblem(StrEnum):
    """Why a refund cannot be matched like this. Same values as the push rejections."""

    NOT_ON_REFUND = "allocation_not_on_refund"
    BAD_ALLOCATION = "bad_allocation"  # zero or less, or the same expense twice
    EXCEED_REFUND = "allocations_exceed_refund"


def check_allocations(
    kind: SplitKind | None, base_amount: Decimal, allocations: Sequence[Allocation]
) -> AllocationProblem | None:
    """The problem with matching a split of `kind`, worth `base_amount` in the base currency,
    to these expenses, if any. Matching only part of a refund is fine: the rest counts on its
    own, as a refund with nothing to pay back."""
    if not allocations:
        return None
    if kind is not SplitKind.REFUND:
        return AllocationProblem.NOT_ON_REFUND
    targets = {a.expense_split_id for a in allocations}
    if len(targets) != len(allocations) or any(a.amount <= 0 for a in allocations):
        return AllocationProblem.BAD_ALLOCATION
    if sum(a.amount for a in allocations) > abs(base_amount):
        return AllocationProblem.EXCEED_REFUND
    return None
