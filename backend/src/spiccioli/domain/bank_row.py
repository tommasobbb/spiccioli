"""BankRow: one row from a bank feed, normalized and independent of the provider.

Importers turn provider-specific payloads (Enable Banking JSON, Satispay CSV...) into
BankRows; everything downstream (fingerprint, ingest, movements) only sees BankRows.
"""

import datetime as dt
from collections.abc import Mapping
from dataclasses import dataclass, field
from enum import StrEnum
from typing import Any

from spiccioli.domain.money import Money


class RowStatus(StrEnum):
    PENDING = "pending"
    BOOKED = "booked"
    REJECTED = "rejected"  # reversed or failed: kept as a source record, never a movement


@dataclass(frozen=True, slots=True)
class BankRow:
    amount: Money  # signed: negative = money leaving the account
    status: RowStatus
    date: dt.date  # when I paid (data del pagamento)
    booking_date: dt.date | None  # when the bank booked it; None while pending
    description: str
    counterparty: str | None = None
    entry_reference: str | None = None  # provider's stable id for the row, when it sends one
    # The part of `amount` paid with meal vouchers (Satispay, data model case 5). It becomes a
    # movement on the meal-voucher account; the rest is a movement on the row's own account.
    meal_vouchers: Money | None = None
    # A card payment abroad: what was paid in the shop's currency, signed like `amount`.
    # Information only: it never enters the fingerprint or the value in the base currency.
    original_amount: Money | None = None
    raw: Mapping[str, Any] = field(default_factory=dict, compare=False, repr=False)

    @property
    def own_amount(self) -> Money:
        """What the row moves on its own account: the amount without the meal-voucher part."""
        return self.amount - self.meal_vouchers if self.meal_vouchers else self.amount
