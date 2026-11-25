"""The shape of an accrual: from the first of a month, 2 to 24 months, not on a transfer."""

import datetime as dt

import pytest

from spiccioli.domain.accrual import Accrual, AccrualProblem, check_accrual
from spiccioli.domain.movement import SplitKind

MARCH = dt.date(2026, 3, 1)


@pytest.mark.parametrize("kind", [SplitKind.EXPENSE, SplitKind.INCOME, SplitKind.REFUND])
def test_an_expense_an_income_or_a_refund_may_count_on_several_months(kind: SplitKind) -> None:
    assert check_accrual(kind, Accrual(MARCH, 12)) is None


@pytest.mark.parametrize("kind", [SplitKind.TRANSFER, None])
def test_a_transfer_or_a_split_not_classified_yet_has_no_accrual(kind: SplitKind | None) -> None:
    assert check_accrual(kind, Accrual(MARCH, 12)) is AccrualProblem.NOT_ON_THIS_KIND


@pytest.mark.parametrize(
    "accrual",
    [Accrual(dt.date(2026, 3, 15), 12), Accrual(MARCH, 1), Accrual(MARCH, 25), Accrual(MARCH, 0)],
)
def test_an_accrual_starts_on_the_first_and_lasts_2_to_24_months(accrual: Accrual) -> None:
    assert check_accrual(SplitKind.EXPENSE, accrual) is AccrualProblem.BAD_ACCRUAL


@pytest.mark.parametrize("months", [2, 24])
def test_2_and_24_months_are_allowed(months: int) -> None:
    assert check_accrual(SplitKind.EXPENSE, Accrual(MARCH, months)) is None
