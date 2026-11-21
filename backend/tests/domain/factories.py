"""Small builders for domain objects in tests."""

from datetime import date
from typing import Any

from spiccioli.domain.bank_row import BankRow, RowStatus
from spiccioli.domain.money import Money


def row(
    amount: str = "-5.00",
    *,
    on: date = date(2026, 11, 20),
    description: str = "Bar Centrale",
    status: RowStatus = RowStatus.BOOKED,
    entry_reference: str | None = None,
    **extra: Any,
) -> BankRow:
    return BankRow(
        amount=Money.parse(amount, "EUR"),
        status=status,
        date=on,
        booking_date=on if status is RowStatus.BOOKED else None,
        description=description,
        entry_reference=entry_reference,
        **extra,
    )
