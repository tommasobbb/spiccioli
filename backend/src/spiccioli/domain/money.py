"""Money: an exact signed amount in a currency.

Rules (see the decision log, 2026-11-21):
- never floating point: `amount` is always a `Decimal`;
- signed: negative means money leaving the account;
- in JSON the amount travels as a string ("-32.10"), never as a number.
"""

import re
from dataclasses import dataclass
from decimal import Decimal, InvalidOperation
from typing import Self, TypedDict

from spiccioli.domain.errors import CurrencyMismatchError, InvalidCurrencyError

_CURRENCY_CODE = re.compile(r"^[A-Z]{3}$")


class MoneyJSON(TypedDict):
    amount: str
    currency: str


@dataclass(frozen=True, slots=True)
class Money:
    amount: Decimal
    currency: str

    def __post_init__(self) -> None:
        if not isinstance(self.amount, Decimal):
            raise TypeError(f"amount must be a Decimal, got {type(self.amount).__name__}")
        if not self.amount.is_finite():
            raise ValueError(f"amount must be finite, got {self.amount}")
        if not _CURRENCY_CODE.match(self.currency):
            raise InvalidCurrencyError(self.currency)

    @classmethod
    def parse(cls, amount: str, currency: str) -> Self:
        """Build from a decimal string such as "-32.10"."""
        try:
            value = Decimal(amount)
        except InvalidOperation as error:
            raise ValueError(f"not a decimal number: {amount!r}") from error
        return cls(value, currency)

    @classmethod
    def from_json(cls, data: MoneyJSON) -> Self:
        if not isinstance(data["amount"], str):
            raise TypeError("amount must be a JSON string, not a number")
        return cls.parse(data["amount"], data["currency"])

    def to_json(self) -> MoneyJSON:
        # format "f" avoids scientific notation (Decimal("1E+2") -> "100")
        return {"amount": format(self.amount, "f"), "currency": self.currency}

    @property
    def is_negative(self) -> bool:
        return self.amount < 0

    def __add__(self, other: Money) -> Money:
        self._require_same_currency(other)
        return Money(self.amount + other.amount, self.currency)

    def __sub__(self, other: Money) -> Money:
        self._require_same_currency(other)
        return Money(self.amount - other.amount, self.currency)

    def __neg__(self) -> Money:
        return Money(-self.amount, self.currency)

    def _require_same_currency(self, other: Money) -> None:
        if other.currency != self.currency:
            raise CurrencyMismatchError(self.currency, other.currency)
