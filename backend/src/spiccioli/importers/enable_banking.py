"""Enable Banking transaction JSON → BankRow.

Field rules (learned on real banks in traccio):
- the amount is unsigned; `credit_debit_indicator` gives the sign (DBIT = money out);
- status BOOK / PDNG / RJCT; anything else is refused so it shows up on the first sync;
- payment date: `transaction_date`; without it, the earlier of `booking_date` and `value_date`,
  since a payment cannot happen after either. Revolut sends no `transaction_date` and a
  `value_date` the day after the booking; Italian banks often book days after the value date.
  PayPal sends only `transaction_date`;
- description: `remittance_information` lines, else the counterparty's name;
- `entry_reference` is the stable id; `transaction_id` changes between sessions;
- a payment in another currency may carry `exchange_rate.instructed_amount`: the amount in the
  shop's currency, unsigned. It is optional information: a malformed one is ignored, not refused.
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

    payment_date = _payment_date(raw)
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
        original_amount=_original_amount(raw, amount),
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


def _original_amount(raw: Mapping[str, Any], amount: Money) -> Money | None:
    exchange = raw.get("exchange_rate")
    instructed = exchange.get("instructed_amount") if isinstance(exchange, Mapping) else None
    if not isinstance(instructed, Mapping):
        return None
    try:
        original = Money(abs(Decimal(instructed["amount"])), instructed["currency"])
    except KeyError, TypeError, InvalidOperation, InvalidCurrencyError, ValueError:
        return None
    if original.currency == amount.currency:
        return None
    return -original if amount.is_negative else original


def _parse_date(value: object) -> dt.date | None:
    if value is None:
        return None
    if not isinstance(value, str):
        raise MalformedRowError("transaction date is malformed")
    try:
        return dt.date.fromisoformat(value[:10])  # some banks send a full datetime
    except ValueError as error:
        raise MalformedRowError("transaction date is malformed") from error


def _payment_date(raw: Mapping[str, Any]) -> dt.date | None:
    if (transaction_date := _parse_date(raw.get("transaction_date"))) is not None:
        return transaction_date
    dates = [_parse_date(raw.get("booking_date")), _parse_date(raw.get("value_date"))]
    return min((d for d in dates if d is not None), default=None)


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
