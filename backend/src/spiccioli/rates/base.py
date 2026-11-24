"""The RateSource port: where the exchange rates come from.

A Protocol only because the tests use a fake source; the ECB is the one real source.
"""

import datetime as dt
from collections.abc import Mapping
from dataclasses import dataclass
from decimal import Decimal
from typing import Protocol


class RateSourceError(Exception):
    """The source could not be reached or sent something we cannot read."""


@dataclass(frozen=True, slots=True)
class PublishedRates:
    """The rates of one business day: how many units of each currency one euro buys."""

    date: dt.date
    per_eur: Mapping[str, Decimal]


class RateSource(Protocol):
    def latest(self) -> PublishedRates:
        """The newest day published."""
        ...

    def recent(self) -> list[PublishedRates]:
        """Every day published in about the last 90 days (as far back as the first bank import)."""
        ...
