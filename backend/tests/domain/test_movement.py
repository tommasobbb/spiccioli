"""Rule 1: the splits of a movement always add up to its amount."""

import pytest

from spiccioli.domain.errors import CurrencyMismatchError, SplitsDoNotAddUpError
from spiccioli.domain.money import Money
from spiccioli.domain.movement import check_splits_add_up


def eur(amount: str) -> Money:
    return Money.parse(amount, "EUR")


def test_splits_that_add_up_are_accepted() -> None:
    check_splits_add_up(eur("-202.00"), [eur("-200"), eur("-2.0000")])


def test_splits_that_do_not_add_up_are_refused() -> None:
    with pytest.raises(SplitsDoNotAddUpError):
        check_splits_add_up(eur("-100.00"), [eur("-25.00"), eur("-70.00")])


def test_a_movement_without_splits_is_refused() -> None:
    with pytest.raises(SplitsDoNotAddUpError):
        check_splits_add_up(eur("-1.20"), [])


def test_splits_in_another_currency_are_refused() -> None:
    with pytest.raises(SplitsDoNotAddUpError):
        check_splits_add_up(eur("-5.00"), [Money.parse("-5.00", "USD")])


def test_splits_in_mixed_currencies_are_refused() -> None:
    with pytest.raises(CurrencyMismatchError):
        check_splits_add_up(eur("-10.00"), [eur("-5.00"), Money.parse("-5.00", "USD")])
