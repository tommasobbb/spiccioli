"""Enable Banking mapping. Payloads are synthetic, shaped like the real ones seen in traccio."""

from datetime import date
from typing import Any

import pytest

from spiccioli.domain.bank_row import RowStatus
from spiccioli.domain.money import Money
from spiccioli.importers import MalformedRowError
from spiccioli.importers.enable_banking import to_bank_row


def entry(**overrides: Any) -> dict[str, Any]:
    base: dict[str, Any] = {
        "entry_reference": "ref-001",
        "transaction_id": "changes-every-session",
        "transaction_amount": {"currency": "EUR", "amount": "32.10"},
        "credit_debit_indicator": "DBIT",
        "status": "BOOK",
        "booking_date": "2026-11-20",
        "value_date": "2026-11-20",
        "transaction_date": "2026-11-19",
        "remittance_information": ["POS 1234 ESSELUNGA", "MILANO"],
        "creditor": {"name": "Esselunga SpA"},
    }
    base.update(overrides)
    return base


def test_debit_is_negative_and_keeps_every_field() -> None:
    row = to_bank_row(entry())

    assert row.amount == Money.parse("-32.10", "EUR")
    assert row.status is RowStatus.BOOKED
    assert row.date == date(2026, 11, 19)  # when I paid, not when the bank booked it
    assert row.booking_date == date(2026, 11, 20)
    assert row.description == "POS 1234 ESSELUNGA MILANO"
    assert row.counterparty == "Esselunga SpA"
    assert row.entry_reference == "ref-001"
    assert row.raw["transaction_id"] == "changes-every-session"


def test_credit_is_positive_and_counterparty_is_the_debtor() -> None:
    row = to_bank_row(
        entry(credit_debit_indicator="CRDT", creditor=None, debtor={"name": "ACME Srl"})
    )

    assert row.amount == Money.parse("32.10", "EUR")
    assert row.counterparty == "ACME Srl"


def test_pending_row_has_no_booking_date_even_if_the_bank_sends_one() -> None:
    row = to_bank_row(entry(status="PDNG"))

    assert row.status is RowStatus.PENDING
    assert row.booking_date is None


def test_paypal_shape_without_dates_and_remittance() -> None:
    row = to_bank_row(
        entry(
            booking_date=None,
            value_date=None,
            transaction_date="2026-11-18",
            remittance_information=[],
            creditor={"name": "Spotify"},
        )
    )

    assert row.date == date(2026, 11, 18)
    assert row.description == "Spotify"


def test_rejected_rows_are_read() -> None:
    assert to_bank_row(entry(status="RJCT")).status is RowStatus.REJECTED


def test_missing_entry_reference_is_none() -> None:
    assert to_bank_row(entry(entry_reference="")).entry_reference is None


@pytest.mark.parametrize(
    ("booking_date", "value_date", "expected"),
    [
        ("2026-11-20", "2026-11-21", date(2026, 11, 20)),  # Revolut: value date the day after
        ("2026-11-23", "2026-11-20", date(2026, 11, 20)),  # Italian bank: booked days later
        (None, "2026-11-20", date(2026, 11, 20)),  # pending: no booking date yet
    ],
)
def test_without_transaction_date_the_payment_is_the_earliest_date(
    booking_date: str | None, value_date: str, expected: date
) -> None:
    row = to_bank_row(
        entry(transaction_date=None, booking_date=booking_date, value_date=value_date)
    )

    assert row.date == expected


def test_transaction_date_wins_when_present() -> None:
    row = to_bank_row(entry(transaction_date="2026-11-19", booking_date="2026-11-18"))

    assert row.date == date(2026, 11, 19)


def test_datetime_dates_are_cut_to_the_day() -> None:
    assert to_bank_row(entry(transaction_date="2026-11-19T23:30:00+01:00")).date == date(
        2026, 11, 19
    )


@pytest.mark.parametrize(
    "overrides",
    [
        {"status": "INFO"},
        {"credit_debit_indicator": "???"},
        {"transaction_amount": {"currency": "EUR", "amount": 32.1}},
        {"transaction_amount": {"currency": "euro", "amount": "32.10"}},
        {"transaction_amount": {"currency": "EUR", "amount": "abc"}},
        {"transaction_date": None, "value_date": None, "booking_date": None},
        {"remittance_information": 42},
    ],
)
def test_malformed_rows_are_refused(overrides: dict[str, Any]) -> None:
    with pytest.raises(MalformedRowError):
        to_bank_row(entry(**overrides))


def test_error_messages_never_contain_values() -> None:
    with pytest.raises(MalformedRowError) as error:
        to_bank_row(entry(transaction_amount={"currency": "EUR", "amount": "SECRET-123"}))

    assert "SECRET-123" not in str(error.value)


def test_missing_required_field_is_refused() -> None:
    raw = entry()
    del raw["transaction_amount"]

    with pytest.raises(MalformedRowError):
        to_bank_row(raw)


def test_a_payment_abroad_keeps_the_amount_in_the_shops_currency() -> None:
    exchange = {
        "unit_currency": "USD",
        "exchange_rate": "1.0963",
        "instructed_amount": {"currency": "USD", "amount": "12.50"},
    }

    row = to_bank_row(entry(exchange_rate=exchange))

    assert row.amount == Money.parse("-32.10", "EUR")
    assert row.original_amount == Money.parse("-12.50", "USD")


def test_a_refund_from_abroad_has_a_positive_original_amount() -> None:
    row = to_bank_row(
        entry(
            credit_debit_indicator="CRDT",
            exchange_rate={"instructed_amount": {"currency": "CHF", "amount": "40.00"}},
        )
    )

    assert row.original_amount == Money.parse("40.00", "CHF")


@pytest.mark.parametrize(
    "exchange",
    [
        None,
        {"unit_currency": "EUR", "exchange_rate": "1"},
        {"instructed_amount": {"currency": "EUR", "amount": "32.10"}},  # same currency
        {"instructed_amount": {"currency": "usd", "amount": "12.50"}},
        {"instructed_amount": {"currency": "USD", "amount": "twelve"}},
        {"instructed_amount": "12.50 USD"},
    ],
)
def test_no_usable_instructed_amount_means_no_original_amount(exchange: Any) -> None:
    row = to_bank_row(entry(exchange_rate=exchange))

    assert row.original_amount is None
