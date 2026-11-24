"""Exchange rates: what an amount in a foreign currency is worth in the user's base currency.

Rules (decision log, "Valute estere"):
- the rates are the ECB reference rates, one set per business day, in units per euro;
- a movement's value in the base currency uses the last rate published on or before its payment
  date (the ECB publishes nothing on weekends and TARGET holidays), never today's rate;
- with a base currency other than the euro the rate is crossed through the euro;
- the result is rounded to the cent, half up, as banks do.
"""

import datetime as dt
from bisect import bisect_right
from collections.abc import Iterable
from decimal import ROUND_HALF_UP, Decimal

from spiccioli.domain.errors import DomainError
from spiccioli.domain.money import Money

EUR = "EUR"
CENT = Decimal("0.01")
# The longest the ECB stays silent is a long weekend (Easter: Thursday → Monday). An older rate
# means we failed to download the ones in between: better no value than a wrong one.
MAX_RATE_AGE = dt.timedelta(days=5)


class MissingRateError(DomainError):
    def __init__(self, currency: str, on: dt.date) -> None:
        super().__init__(f"no {currency} rate on or shortly before {on.isoformat()}")
        self.currency = currency
        self.on = on


class Rates:
    """Published rates, looked up on or before a date. Built from (date, currency, per_eur) rows,
    where `per_eur` is how many units of the currency one euro buys."""

    def __init__(self, rows: Iterable[tuple[dt.date, str, Decimal]] = ()) -> None:
        by_currency: dict[str, list[tuple[dt.date, Decimal]]] = {}
        for day, currency, per_eur in rows:
            by_currency.setdefault(currency, []).append((day, per_eur))
        self._days: dict[str, list[dt.date]] = {}
        self._values: dict[str, list[Decimal]] = {}
        for currency, published in by_currency.items():
            published.sort()
            self._days[currency] = [day for day, _ in published]
            self._values[currency] = [value for _, value in published]

    def per_eur(self, currency: str, on: dt.date) -> Decimal:
        if currency == EUR:
            return Decimal(1)
        days = self._days.get(currency, [])
        index = bisect_right(days, on)
        if index == 0 or on - days[index - 1] > MAX_RATE_AGE:
            raise MissingRateError(currency, on)
        return self._values[currency][index - 1]


def to_base(money: Money, on: dt.date, base_currency: str, rates: Rates) -> Money:
    """`money`, paid on `on`, in `base_currency`. Raises MissingRateError without a rate."""
    if money.currency == base_currency:
        return money
    factor = rates.per_eur(base_currency, on) / rates.per_eur(money.currency, on)
    return Money((money.amount * factor).quantize(CENT, ROUND_HALF_UP), base_currency)


def skips_business_days(last_stored: dt.date, published: dt.date) -> bool:
    """Whether a weekday lies strictly between the last stored rates and the newest published
    ones: then a single day's file is not enough, the missing days must be downloaded too.
    TARGET holidays count as weekdays here, which costs at most a useless download."""
    day = last_stored + dt.timedelta(days=1)
    while day < published:
        if day.weekday() < 5:
            return True
        day += dt.timedelta(days=1)
    return False
