"""What an advance can look like, and on which split (domain/advances.py)."""

from decimal import Decimal

import pytest

from spiccioli.domain.advances import Advance, AdvanceMode, AdvanceProblem, check_advance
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
