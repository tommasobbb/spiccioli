import datetime as dt
from decimal import Decimal

import pytest

from spiccioli.domain.money import Money
from spiccioli.domain.rates import MissingRateError, Rates, skips_business_days, to_base

FRIDAY = dt.date(2026, 11, 20)
MONDAY = dt.date(2026, 11, 23)

RATES = Rates(
    [
        (dt.date(2026, 11, 19), "CHF", Decimal("0.9300")),
        (FRIDAY, "CHF", Decimal("0.9400")),
        (FRIDAY, "USD", Decimal("1.0500")),
        (MONDAY, "CHF", Decimal("0.9500")),
    ]
)


def test_same_currency_is_returned_as_it_is() -> None:
    money = Money(Decimal("-40.00"), "EUR")

    assert to_base(money, FRIDAY, "EUR", Rates()) is money


def test_foreign_amount_is_divided_by_the_rate_of_its_day() -> None:
    assert to_base(Money(Decimal("-47.00"), "CHF"), FRIDAY, "EUR", RATES) == Money(
        Decimal("-50.00"), "EUR"
    )


def test_a_weekend_payment_uses_fridays_rate() -> None:
    saturday = FRIDAY + dt.timedelta(days=1)

    assert to_base(Money(Decimal("9.40"), "CHF"), saturday, "EUR", RATES).amount == Decimal("10.00")


def test_a_euro_amount_in_a_foreign_base_currency_is_multiplied() -> None:
    assert to_base(Money(Decimal("10.00"), "EUR"), FRIDAY, "CHF", RATES) == Money(
        Decimal("9.40"), "CHF"
    )


def test_two_foreign_currencies_cross_through_the_euro() -> None:
    # 10.50 USD = 10 EUR = 9.40 CHF
    assert to_base(Money(Decimal("10.50"), "USD"), FRIDAY, "CHF", RATES).amount == Decimal("9.40")


def test_the_result_is_rounded_to_the_cent_half_up() -> None:
    rates = Rates([(FRIDAY, "CHF", Decimal("2"))])

    assert to_base(Money(Decimal("0.05"), "CHF"), FRIDAY, "EUR", rates).amount == Decimal("0.03")
    assert to_base(Money(Decimal("-0.05"), "CHF"), FRIDAY, "EUR", rates).amount == Decimal("-0.03")


def test_a_currency_without_rates_is_missing() -> None:
    with pytest.raises(MissingRateError) as error:
        to_base(Money(Decimal("1"), "TRY"), FRIDAY, "EUR", RATES)

    assert (error.value.currency, error.value.on) == ("TRY", FRIDAY)


def test_a_day_before_the_first_rate_is_missing() -> None:
    with pytest.raises(MissingRateError):
        to_base(Money(Decimal("1"), "CHF"), dt.date(2026, 11, 18), "EUR", RATES)


def test_a_rate_older_than_a_long_weekend_is_not_used() -> None:
    a_week_later = MONDAY + dt.timedelta(days=7)

    with pytest.raises(MissingRateError):
        to_base(Money(Decimal("1"), "CHF"), a_week_later, "EUR", RATES)


@pytest.mark.parametrize(
    ("last_stored", "published", "skips"),
    [
        (FRIDAY, MONDAY, False),  # a weekend in between
        (MONDAY, MONDAY + dt.timedelta(days=1), False),
        (MONDAY, MONDAY + dt.timedelta(days=2), True),  # Tuesday is missing
        (MONDAY, MONDAY, False),
    ],
)
def test_skips_business_days(last_stored: dt.date, published: dt.date, skips: bool) -> None:
    assert skips_business_days(last_stored, published) is skips
