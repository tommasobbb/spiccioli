"""Rule conditions: at least one, and a sensible amount range."""

from decimal import Decimal
from uuid import uuid7

import pytest

from spiccioli.domain.rules import RuleProblem, check_rule, clean_text


def check(
    text: str | None = None,
    *,
    account: bool = False,
    low: str | None = None,
    high: str | None = None,
) -> RuleProblem | None:
    return check_rule(
        text=text,
        account_id=uuid7() if account else None,
        amount_min=Decimal(low) if low is not None else None,
        amount_max=Decimal(high) if high is not None else None,
    )


@pytest.mark.parametrize(
    ("text", "account", "low", "high"),
    [
        ("esselunga", False, None, None),
        (None, True, None, None),
        (None, False, "1", None),
        (None, False, None, "3"),
        (None, False, "1", "3"),
        (None, False, "2", "2"),
    ],
)
def test_one_condition_is_enough(
    text: str | None, account: bool, low: str | None, high: str | None
) -> None:
    assert check(text, account=account, low=low, high=high) is None


@pytest.mark.parametrize("text", [None, "", "   "])
def test_a_rule_without_conditions_is_refused(text: str | None) -> None:
    assert check(text) is RuleProblem.NO_CONDITION


@pytest.mark.parametrize(("low", "high"), [("3", "1"), ("-1", None), (None, "-2")])
def test_a_bad_amount_range_is_refused(low: str | None, high: str | None) -> None:
    assert check("bar", low=low, high=high) is RuleProblem.BAD_AMOUNT_RANGE


def test_text_is_trimmed() -> None:
    assert clean_text("  Esselunga ") == "Esselunga"
    assert clean_text(" ") is None
