"""Satispay export (.xlsx) → BankRows.

The app's "Esporta movimenti" gives an Excel file; its first sheet holds one payment per row.
Columns are found by their (Italian) header, not by position. Field rules, from a real export:
- `Importo` is the signed total; it is paid from the Satispay balance (`Disponibilità`), meal
  vouchers (`Buoni Pasto`) and gift vouchers (`Buoni Acquisto`); a part that is zero has no cell.
  The parts must add up to the total;
- the meal-voucher part becomes a movement on the meal-voucher account (data model, case 5);
  rows with gift vouchers are refused: there is no account for them yet;
- `Data` is an Excel serial day number in Rome wall-clock time: its integer part is the day;
- `Stato` is a label with an emoji: Approvato / In corso / Annullato;
- `ID` is Satispay's stable id for the payment: re-importing a file finds the same rows.

Numbers are read from the cell text, never through a float. The file is read with the standard
library only: a zip of XML parts. Sizes are capped and DTDs refused (no entity tricks).
"""

import datetime as dt
import logging
import re
import zipfile
from collections.abc import Iterator, Mapping
from dataclasses import dataclass
from decimal import Decimal, InvalidOperation
from io import BytesIO
from posixpath import join, normpath
from xml.etree import ElementTree

from spiccioli.domain.bank_row import BankRow, RowStatus
from spiccioli.domain.money import Money
from spiccioli.importers import MalformedRowError

logger = logging.getLogger(__name__)

CURRENCY = "EUR"  # Satispay works in euros only
MAX_FILE_BYTES = 5 * 1024 * 1024
MAX_PART_BYTES = 20 * 1024 * 1024  # one XML part, uncompressed
_MAX_PARTS = 100

# Headers of the columns we read (the ID header goes on with a note for customer care).
DATE, NAME, DESCRIPTION, AMOUNT, STATUS = "Data", "Nome", "Descrizione", "Importo", "Stato"
BALANCE, MEAL_VOUCHERS, GIFT_VOUCHERS = "Disponibilità", "Buoni Pasto", "Buoni Acquisto"
ID = "ID"
_REQUIRED = (DATE, NAME, AMOUNT, STATUS, ID)

_STATUS = {
    "approvato": RowStatus.BOOKED,
    "in corso": RowStatus.PENDING,
    "annullato": RowStatus.REJECTED,
}
_LEADING_SYMBOLS = re.compile(r"^\W+")
_EXCEL_EPOCH = dt.date(1899, 12, 30)  # serial 1 = 1900-01-01, after Excel's leap-year bug
_CENT = Decimal("0.01")

_MAIN = "{http://schemas.openxmlformats.org/spreadsheetml/2006/main}"
_REL = "{http://schemas.openxmlformats.org/officeDocument/2006/relationships}"
_PKG_REL = "{http://schemas.openxmlformats.org/package/2006/relationships}"


class UnreadableFileError(ValueError):
    """The file is not a Satispay export we can read. Messages never contain file content."""


class UnsupportedRowError(ValueError):
    """A well-formed row we cannot import yet (paid with gift vouchers)."""


@dataclass(frozen=True, slots=True)
class SatispayExport:
    rows: list[BankRow]
    skipped: int  # malformed rows and rows we cannot import yet


def read_export(content: bytes) -> SatispayExport:
    rows, skipped = [], 0
    for raw in read_sheet_rows(content):
        try:
            rows.append(to_bank_row(raw))
        except (MalformedRowError, UnsupportedRowError) as error:
            logger.info("skipping a Satispay row: %s", error)
            skipped += 1
    return SatispayExport(rows=rows, skipped=skipped)


def to_bank_row(raw: Mapping[str, str]) -> BankRow:
    total = _amount(raw.get(AMOUNT))
    if total is None:
        raise MalformedRowError("row has no amount")
    balance = _amount(raw.get(BALANCE)) or Decimal(0)
    meal_vouchers = _amount(raw.get(MEAL_VOUCHERS)) or Decimal(0)
    gift_vouchers = _amount(raw.get(GIFT_VOUCHERS)) or Decimal(0)
    if balance + meal_vouchers + gift_vouchers != total:
        raise MalformedRowError("row parts do not add up to its amount")
    if gift_vouchers:
        raise UnsupportedRowError("row is paid with gift vouchers")

    status = _STATUS.get(_LEADING_SYMBOLS.sub("", raw.get(STATUS, "")).strip().casefold())
    if status is None:
        raise MalformedRowError("row has an unsupported status")
    entry_reference = raw.get(ID, "").strip()
    if not entry_reference:
        raise MalformedRowError("row has no id")
    date = _date(raw.get(DATE))
    return BankRow(
        amount=Money(total, CURRENCY),
        status=status,
        date=date,
        booking_date=date if status is RowStatus.BOOKED else None,
        description=raw.get(DESCRIPTION, "").strip(),
        counterparty=raw.get(NAME, "").strip() or None,
        entry_reference=entry_reference,
        meal_vouchers=Money(meal_vouchers, CURRENCY) if meal_vouchers else None,
        raw=dict(raw),
    )


def _amount(text: str | None) -> Decimal | None:
    if text is None or not text.strip():
        return None
    try:
        value = Decimal(text.strip())
    except InvalidOperation as error:
        raise MalformedRowError("row amount is malformed") from error
    if not value.is_finite() or value != value.quantize(_CENT):
        raise MalformedRowError("row amount is malformed")
    return value


def _date(text: str | None) -> dt.date:
    try:
        serial = Decimal((text or "").strip())
        return _EXCEL_EPOCH + dt.timedelta(days=int(serial))
    except (InvalidOperation, ValueError, OverflowError) as error:
        raise MalformedRowError("row date is malformed") from error


# --- the xlsx package -------------------------------------------------------------------------


def read_sheet_rows(content: bytes) -> Iterator[dict[str, str]]:
    """The first sheet's rows after the header, as {header: cell text}. Empty cells are absent."""
    if len(content) > MAX_FILE_BYTES:
        raise UnreadableFileError("file is too large")
    try:
        package = zipfile.ZipFile(BytesIO(content))
    except zipfile.BadZipFile as error:
        raise UnreadableFileError("file is not an xlsx workbook") from error
    with package:
        if len(package.infolist()) > _MAX_PARTS:
            raise UnreadableFileError("file has too many parts")
        shared = _shared_strings(package)
        sheet = _xml(package, _first_sheet_path(package))
        lines = (_cells(row, shared) for row in sheet.iter(f"{_MAIN}row"))
        columns = next(lines, None)
        if columns is None or any(name not in _header_names(columns) for name in _REQUIRED):
            raise UnreadableFileError("file is not a Satispay export")
        headers = {column: _header_name(text) for column, text in columns.items()}
        for cells in lines:
            row = {headers[c]: text for c, text in cells.items() if c in headers and text != ""}
            if row:
                yield row


def _header_name(text: str) -> str:
    """'ID (Comunicalo all'Assistenza Clienti...)' → 'ID'; other headers stay as they are."""
    text = text.strip()
    return ID if text.startswith(f"{ID} (") else text


def _header_names(columns: Mapping[str, str]) -> set[str]:
    return {_header_name(text) for text in columns.values()}


def _first_sheet_path(package: zipfile.ZipFile) -> str:
    workbook = _xml(package, "xl/workbook.xml")
    sheet = workbook.find(f"{_MAIN}sheets/{_MAIN}sheet")
    rel_id = sheet.get(f"{_REL}id") if sheet is not None else None
    for rel in _xml(package, "xl/_rels/workbook.xml.rels").iter(f"{_PKG_REL}Relationship"):
        target = rel.get("Target")
        if rel.get("Id") == rel_id and target:
            # relative to xl/, or absolute from the package root
            return target.lstrip("/") if target.startswith("/") else normpath(join("xl", target))
    raise UnreadableFileError("workbook has no sheet")


def _shared_strings(package: zipfile.ZipFile) -> list[str]:
    if "xl/sharedStrings.xml" not in package.namelist():
        return []
    root = _xml(package, "xl/sharedStrings.xml")
    return ["".join(t.text or "" for t in item.iter(f"{_MAIN}t")) for item in root]


def _cells(row: ElementTree.Element, shared: list[str]) -> dict[str, str]:
    """{column letters: text} for one <row>."""
    cells = {}
    for position, cell in enumerate(row.iter(f"{_MAIN}c")):
        reference = cell.get("r")
        column = reference.rstrip("0123456789") if reference else _column_letters(position)
        cells[column] = _cell_text(cell, shared)
    return cells


def _cell_text(cell: ElementTree.Element, shared: list[str]) -> str:
    kind = cell.get("t")
    if kind == "inlineStr":
        return "".join(t.text or "" for t in cell.iter(f"{_MAIN}t"))
    value = cell.findtext(f"{_MAIN}v") or ""
    if kind == "s":
        try:
            return shared[int(value)]
        except (ValueError, IndexError) as error:
            raise UnreadableFileError("cell points to a missing string") from error
    return value


def _column_letters(index: int) -> str:
    letters = ""
    index += 1
    while index:
        index, remainder = divmod(index - 1, 26)
        letters = chr(ord("A") + remainder) + letters
    return letters


def _xml(package: zipfile.ZipFile, name: str) -> ElementTree.Element:
    try:
        info = package.getinfo(name)
    except KeyError as error:
        raise UnreadableFileError("workbook part is missing") from error
    if info.file_size > MAX_PART_BYTES:
        raise UnreadableFileError("workbook part is too large")
    try:
        with package.open(info) as part:
            data = part.read(MAX_PART_BYTES + 1)  # the declared size may lie
    except (zipfile.BadZipFile, OSError, NotImplementedError) as error:
        raise UnreadableFileError("workbook part cannot be read") from error
    if len(data) > MAX_PART_BYTES:
        raise UnreadableFileError("workbook part is too large")
    if b"<!DOCTYPE" in data or b"<!ENTITY" in data:
        raise UnreadableFileError("workbook part declares a DTD")
    try:
        return ElementTree.fromstring(data)
    except ElementTree.ParseError as error:
        raise UnreadableFileError("workbook part is not valid XML") from error
