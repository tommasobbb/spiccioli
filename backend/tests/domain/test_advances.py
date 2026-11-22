"""What an advance and a refund's allocations can look like (domain/advances.py)."""

from decimal import Decimal
from uuid import uuid7

import pytest

from spiccioli.domain.advances import (
    Advance,
    AdvanceMode,
    AdvanceProblem,
    Allocation,
    AllocationProblem,
    Debtor,
    check_advance,
    check_allocations,
)
from spiccioli.domain.movement import SplitKind


@pytest.mark.parametrize(
    "advance",
    [
        Advance(AdvanceMode.EQUAL_SPLIT, parts=4),
        Advance(AdvanceMode.MY_PART, my_part=Decimal("25")),
        Advance(AdvanceMode.MY_PART, my_part=Decimal("0")),  # I paid only for the others
        Advance(AdvanceMode.UNKNOWN),
    ],
)
def test_an_advance_that_makes_sense_on_an_expense_is_fine(advance: Advance) -> None:
    assert check_advance(SplitKind.EXPENSE, advance) is None


@pytest.mark.parametrize("kind", [None, SplitKind.INCOME, SplitKind.TRANSFER, SplitKind.REFUND])
def test_an_advance_is_only_on_an_expense(kind: SplitKind | None) -> None:
    problem = check_advance(kind, Advance(AdvanceMode.UNKNOWN))

    assert problem is AdvanceProblem.NOT_ON_EXPENSE


@pytest.mark.parametrize(
    "advance",
    [
        Advance(AdvanceMode.EQUAL_SPLIT),  # divided by how many?
        Advance(AdvanceMode.EQUAL_SPLIT, parts=1),  # only me: not an advance
        Advance(AdvanceMode.EQUAL_SPLIT, parts=4, my_part=Decimal("25")),
        Advance(AdvanceMode.MY_PART),
        Advance(AdvanceMode.MY_PART, my_part=Decimal("-25")),
        Advance(AdvanceMode.MY_PART, parts=4, my_part=Decimal("25")),
        Advance(AdvanceMode.UNKNOWN, parts=4),
        Advance(AdvanceMode.UNKNOWN, my_part=Decimal("25")),
    ],
)
def test_an_advance_that_makes_no_sense_is_refused(advance: Advance) -> None:
    assert check_advance(SplitKind.EXPENSE, advance) is AdvanceProblem.BAD_ADVANCE


def test_matching_part_of_a_refund_is_fine() -> None:
    allocations = [Allocation(uuid7(), Decimal("30")), Allocation(uuid7(), Decimal("40"))]

    assert check_allocations(SplitKind.REFUND, Decimal("75"), allocations) is None


def test_no_allocations_is_fine_on_any_split() -> None:
    assert check_allocations(SplitKind.INCOME, Decimal("75"), []) is None


@pytest.mark.parametrize(
    ("kind", "amounts", "problem"),
    [
        (SplitKind.INCOME, ["75"], AllocationProblem.NOT_ON_REFUND),
        (SplitKind.REFUND, ["0"], AllocationProblem.BAD_ALLOCATION),
        (SplitKind.REFUND, ["-5"], AllocationProblem.BAD_ALLOCATION),
        (SplitKind.REFUND, ["50", "25.01"], AllocationProblem.EXCEED_REFUND),
    ],
)
def test_a_refund_matched_wrong_is_refused(
    kind: SplitKind, amounts: list[str], problem: AllocationProblem
) -> None:
    allocations = [Allocation(uuid7(), Decimal(a)) for a in amounts]

    assert check_allocations(kind, Decimal("75"), allocations) is problem


def test_the_same_expense_twice_is_refused() -> None:
    target = uuid7()
    twice = [Allocation(target, Decimal("10")), Allocation(target, Decimal("10"))]

    assert check_allocations(SplitKind.REFUND, Decimal("75"), twice) is (
        AllocationProblem.BAD_ALLOCATION
    )


MARCO, LUCA = uuid7(), uuid7()


@pytest.mark.parametrize(
    "advance",
    [
        Advance(AdvanceMode.EQUAL_SPLIT, parts=4, debtors=(Debtor(MARCO), Debtor(LUCA))),
        Advance(
            AdvanceMode.EQUAL_SPLIT, parts=3, debtors=(Debtor(MARCO, Decimal("40")), Debtor(LUCA))
        ),
        Advance(AdvanceMode.MY_PART, my_part=Decimal("25"), debtors=(Debtor(MARCO, Decimal(0)),)),
        Advance(AdvanceMode.UNKNOWN, debtors=(Debtor(MARCO), Debtor(LUCA))),
    ],
)
def test_debtors_that_make_sense_are_fine(advance: Advance) -> None:
    assert check_advance(SplitKind.EXPENSE, advance) is None


@pytest.mark.parametrize(
    "advance",
    [
        Advance(AdvanceMode.EQUAL_SPLIT, parts=4, debtors=(Debtor(MARCO), Debtor(MARCO))),
        Advance(AdvanceMode.EQUAL_SPLIT, parts=2, debtors=(Debtor(MARCO), Debtor(LUCA))),
        Advance(AdvanceMode.MY_PART, my_part=Decimal("25"), debtors=(Debtor(MARCO, Decimal(-1)),)),
        Advance(AdvanceMode.UNKNOWN, debtors=(Debtor(MARCO, Decimal("10")),)),
    ],
    ids=["same person twice", "more than the others", "share below zero", "share when unknown"],
)
def test_debtors_that_make_no_sense_are_refused(advance: Advance) -> None:
    assert check_advance(SplitKind.EXPENSE, advance) is AdvanceProblem.BAD_DEBTORS


def test_only_a_refund_says_who_sent_it() -> None:
    assert check_allocations(SplitKind.REFUND, Decimal("25"), [], MARCO) is None
    problem = check_allocations(SplitKind.INCOME, Decimal("25"), [], MARCO)
    assert problem is AllocationProblem.PERSON_NOT_ON_REFUND
