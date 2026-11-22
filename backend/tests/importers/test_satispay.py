"""Satispay export mapping. The fixture is a real export's package with invented rows."""

from datetime import date

import pytest

from spiccioli.domain.bank_row import RowStatus
from spiccioli.domain.money import Money
from spiccioli.importers import MalformedRowError
from spiccioli.importers.satispay import (
    MAX_FILE_BYTES,
    UnreadableFileError,
    UnsupportedRowError,
    read_export,
    to_bank_row,
)
from tests.importers.satispay_files import FIXTURE, workbook


def eur(amount: str) -> Money:
    return Money.parse(amount, "EUR")


def raw(**overrides: str) -> dict[str, str]:
    base = {
        "Data": "46345.5322685185",
        "Nome": "Trattoria Esempio",
        "Importo": "-11",
        "Tipo": "🏬 a un Negozio",
        "Stato": "✅ Approvato",
        "Disponibilità": "-1",
        "Buoni Pasto": "-10",
        "ID": "id-1",
    }
    base.update(overrides)
    return {key: value for key, value in base.items() if value}


# --- the fixture, row by row ------------------------------------------------------------------


def test_fixture_reads_every_row() -> None:
    export = read_export(FIXTURE.read_bytes())

    assert export.skipped == 0
    assert [row.entry_reference for row in export.rows] == [
        f"01a1f3a1-0000-7000-8000-00000000000{n}" for n in "123456789a"
    ]


def test_mixed_payment_splits_balance_and_meal_vouchers() -> None:
    row = read_export(FIXTURE.read_bytes()).rows[1]

    assert row.amount == eur("-41.1")
    assert row.meal_vouchers == eur("-40")
    assert row.own_amount == eur("-1.1")
    assert row.counterparty == "Pizzeria Finta"
    assert row.description == ""
    assert row.date == row.booking_date == date(2026, 11, 18)


def test_payment_with_meal_vouchers_only_leaves_nothing_on_the_balance() -> None:
    row = read_export(FIXTURE.read_bytes()).rows[2]

    assert row.meal_vouchers == eur("-10")
    assert row.own_amount == eur("0")


def test_two_identical_coffees_on_the_same_day_are_two_rows() -> None:
    first, second = read_export(FIXTURE.read_bytes()).rows[3:5]

    assert (first.amount, first.date, first.counterparty) == (
        second.amount,
        second.date,
        second.counterparty,
    )
    assert first.entry_reference != second.entry_reference


def test_money_from_a_person_keeps_the_description_and_the_type_in_raw() -> None:
    row = read_export(FIXTURE.read_bytes()).rows[5]

    assert row.amount == eur("15")
    assert row.meal_vouchers is None
    assert row.description == "cena"
    assert row.raw["Tipo"] == "👤 da una Persona"


@pytest.mark.parametrize(
    ("index", "status", "booking_date"),
    [
        (6, RowStatus.BOOKED, date(2026, 11, 15)),  # top-up from the bank
        (7, RowStatus.REJECTED, None),  # cancelled
        (8, RowStatus.BOOKED, date(2026, 11, 14)),  # refund
        (9, RowStatus.PENDING, None),  # in progress
    ],
)
def test_status_and_booking_date(index: int, status: RowStatus, booking_date: date | None) -> None:
    row = read_export(FIXTURE.read_bytes()).rows[index]

    assert row.status is status
    assert row.booking_date == booking_date


# --- one row ----------------------------------------------------------------------------------


def test_date_is_the_day_of_the_excel_serial_without_time_zone_shifts() -> None:
    assert to_bank_row(raw(Data="46345.99")).date == date(2026, 11, 19)


def test_amounts_are_read_from_text_without_floats() -> None:
    row = to_bank_row(raw(Importo="-0.3", Disponibilità="-0.1", **{"Buoni Pasto": "-0.2"}))

    assert row.own_amount == eur("-0.1")  # 0.1 + 0.2 == 0.3 here, unlike with floats


def test_parts_that_do_not_add_up_are_malformed() -> None:
    with pytest.raises(MalformedRowError, match="add up"):
        to_bank_row(raw(Importo="-12"))


def test_gift_vouchers_are_not_supported_yet() -> None:
    with pytest.raises(UnsupportedRowError):
        to_bank_row(raw(Importo="-16", **{"Buoni Acquisto": "-5"}))


@pytest.mark.parametrize(
    "overrides",
    [
        {"Importo": ""},
        {"Importo": "abc"},
        {"Importo": "-11.001", "Disponibilità": "-1.001"},  # not whole cents
        {"Stato": "🤔 Boh"},
        {"ID": ""},
        {"Data": ""},
        {"Data": "NaN"},
    ],
)
def test_malformed_rows(overrides: dict[str, str]) -> None:
    with pytest.raises(MalformedRowError) as error:
        to_bank_row(raw(**overrides))

    assert "Trattoria" not in str(error.value)
    assert "11" not in str(error.value)


# --- the file ---------------------------------------------------------------------------------


def test_bad_rows_are_skipped_and_counted() -> None:
    good = ["46345.5", "Bar", "", "-1", "", "✅ Approvato", "-1", "", "", "", "id-1"]
    gift = ["46345.5", "Bar", "", "-5", "", "✅ Approvato", "", "", "-5", "", "id-2"]
    broken = ["46345.5", "Bar", "", "-1", "", "✅ Approvato", "-2", "", "", "", "id-3"]

    export = read_export(workbook([good, gift, broken]))

    assert [row.entry_reference for row in export.rows] == ["id-1"]
    assert export.skipped == 2


def test_shared_strings_are_resolved() -> None:
    row = ["46345.5", "Bar", "caffè", "-1", "", "✅ Approvato", "-1", "", "", "", "id-1"]

    (bank_row,) = read_export(workbook([row], shared_strings=True)).rows

    assert bank_row.description == "caffè"
    assert bank_row.amount == eur("-1")


@pytest.mark.parametrize(
    "content",
    [
        b"Data,Nome,Importo\n",  # a CSV, not a workbook
        b"PK\x03\x04 broken zip",
        b"x" * (MAX_FILE_BYTES + 1),
    ],
)
def test_files_that_are_not_workbooks_are_refused(content: bytes) -> None:
    with pytest.raises(UnreadableFileError):
        read_export(content)


def test_a_workbook_without_satispay_columns_is_refused() -> None:
    sheet = (
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>'
        '<row r="1"><c r="A1" t="str"><v>Date</v></c></row></sheetData></worksheet>'
    )
    with pytest.raises(UnreadableFileError, match="not a Satispay export"):
        read_export(workbook([], sheet_xml=sheet))


def test_xml_with_a_dtd_is_refused() -> None:
    sheet = '<?xml version="1.0"?><!DOCTYPE x [<!ENTITY a "aaaa">]><worksheet/>'
    with pytest.raises(UnreadableFileError, match="DTD"):
        read_export(workbook([], sheet_xml=sheet))
