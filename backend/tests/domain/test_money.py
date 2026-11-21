from decimal import Decimal

import pytest

from spiccioli.domain.errors import CurrencyMismatchError, InvalidCurrencyError
from spiccioli.domain.money import Money, MoneyJSON


def test_parse_keeps_the_exact_value() -> None:
    money = Money.parse("0.1", "EUR")

    assert money.amount == Decimal("0.1")


def test_json_round_trip_uses_a_string_amount() -> None:
    money = Money.parse("-32.10", "EUR")

    data = money.to_json()

    assert data == {"amount": "-32.10", "currency": "EUR"}
    assert Money.from_json(data) == money


def test_to_json_never_uses_scientific_notation() -> None:
    assert Money(Decimal("1E+2"), "EUR").to_json()["amount"] == "100"


def test_float_amount_is_rejected() -> None:
    with pytest.raises(TypeError):
        Money(0.1, "EUR")  # type: ignore[arg-type]


def test_numeric_json_amount_is_rejected() -> None:
    data: MoneyJSON = {"amount": -32.1, "currency": "EUR"}  # type: ignore[typeddict-item]

    with pytest.raises(TypeError):
        Money.from_json(data)


@pytest.mark.parametrize("currency", ["eur", "EURO", "", "E1R"])
def test_invalid_currency_is_rejected(currency: str) -> None:
    with pytest.raises(InvalidCurrencyError):
        Money.parse("1", currency)


def test_not_a_number_is_rejected() -> None:
    with pytest.raises(ValueError, match="not a decimal number"):
        Money.parse("dieci", "EUR")


def test_infinite_amount_is_rejected() -> None:
    with pytest.raises(ValueError, match="finite"):
        Money(Decimal("Infinity"), "EUR")


def test_add_and_subtract_same_currency() -> None:
    a = Money.parse("100.00", "EUR")
    b = Money.parse("-25.50", "EUR")

    assert a + b == Money.parse("74.50", "EUR")
    assert a - b == Money.parse("125.50", "EUR")


def test_combining_different_currencies_raises() -> None:
    with pytest.raises(CurrencyMismatchError):
        Money.parse("1", "EUR") + Money.parse("1", "USD")


def test_negation_and_sign() -> None:
    expense = Money.parse("-3.00", "EUR")

    assert expense.is_negative
    assert not (-expense).is_negative
