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
    raw: Mapping[str, Any] = field(default_factory=dict, compare=False, repr=False)
