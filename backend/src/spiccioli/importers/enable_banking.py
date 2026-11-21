"""Enable Banking transaction JSON → BankRow.

Field rules (learned on real banks in traccio):
- the amount is unsigned; `credit_debit_indicator` gives the sign (DBIT = money out);
- status BOOK / PDNG / RJCT; anything else is refused so it shows up on the first sync;
- payment date: `transaction_date`, else `value_date`, else `booking_date`
  (PayPal sends only `transaction_date`);
- description: `remittance_information` lines, else the counterparty's name;
- `entry_reference` is the stable id; `transaction_id` changes between sessions.
"""

import datetime as dt
from collections.abc import Mapping
from decimal import Decimal, InvalidOperation
from typing import Any

from spiccioli.domain.bank_row import BankRow, RowStatus
from spiccioli.domain.errors import InvalidCurrencyError
from spiccioli.domain.money import Money
from spiccioli.importers import MalformedRowError

_STATUS = {"BOOK": RowStatus.BOOKED, "PDNG": RowStatus.PENDING, "RJCT": RowStatus.REJECTED}
_DEBIT, _CREDIT = "DBIT", "CRDT"
# on a debit the interesting party is who I paid; on a credit, who paid me
_COUNTERPARTY_SIDE = {_DEBIT: "creditor", _CREDIT: "debtor"}
_PAYMENT_DATE_FIELDS = ("transaction_date", "value_date", "booking_date")


def to_bank_row(raw: Mapping[str, Any]) -> BankRow:
    try:
        amount_field = raw["transaction_amount"]
        indicator = raw["credit_debit_indicator"]
        status_code = raw["status"]
        amount = _signed_amount(amount_field["amount"], amount_field["currency"], indicator)
    except (KeyError, TypeError) as error:
        raise MalformedRowError("transaction is missing a required field") from error

    status = _STATUS.get(status_code) if isinstance(status_code, str) else None
    if status is None:
        raise MalformedRowError("transaction has an unsupported status")

    payment_date = _first_date(raw, _PAYMENT_DATE_FIELDS)
    if payment_date is None:
        raise MalformedRowError("transaction has no date")

    counterparty = _counterparty(raw, indicator)
    return BankRow(
        amount=amount,
        status=status,
        date=payment_date,
        booking_date=_parse_date(raw.get("booking_date")) if status is RowStatus.BOOKED else None,
        description=_remittance(raw.get("remittance_information")) or counterparty or "",
        counterparty=counterparty,
        entry_reference=raw.get("entry_reference") or None,
        raw=raw,
    )


def _signed_amount(value: object, currency: object, indicator: object) -> Money:
    if not isinstance(value, str) or not isinstance(currency, str):
        raise MalformedRowError("transaction amount is malformed")
    try:
        magnitude = abs(Decimal(value))
        money = Money(magnitude, currency)
    except (InvalidOperation, InvalidCurrencyError, ValueError) as error:
        raise MalformedRowError("transaction amount is malformed") from error
    if indicator == _DEBIT:
        return -money
    if indicator == _CREDIT:
        return money
    raise MalformedRowError("transaction has an unknown credit/debit indicator")


def _parse_date(value: object) -> dt.date | None:
    if value is None:
        return None
    if not isinstance(value, str):
        raise MalformedRowError("transaction date is malformed")
    try:
        return dt.date.fromisoformat(value[:10])  # some banks send a full datetime
    except ValueError as error:
        raise MalformedRowError("transaction date is malformed") from error


def _first_date(raw: Mapping[str, Any], fields: tuple[str, ...]) -> dt.date | None:
    for name in fields:
        parsed = _parse_date(raw.get(name))
        if parsed is not None:
            return parsed
    return None


def _remittance(value: object) -> str:
    if value is None:
        return ""
    if isinstance(value, str):
        return value.strip()
    if isinstance(value, list):
        return " ".join(str(line).strip() for line in value if line).strip()
    raise MalformedRowError("transaction remittance information is malformed")


def _counterparty(raw: Mapping[str, Any], indicator: object) -> str | None:
    side = _COUNTERPARTY_SIDE.get(indicator) if isinstance(indicator, str) else None
    party = raw.get(side) if side else None
    name = party.get("name") if isinstance(party, Mapping) else None
    return name.strip() or None if isinstance(name, str) else None
