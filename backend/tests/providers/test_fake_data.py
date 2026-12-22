"""The fake bank's invented movements: stable over time, readable by the real importer."""

import datetime as dt

from spiccioli.importers.enable_banking import to_bank_row
from spiccioli.providers.fake_data import current_account_rows, savings_account_rows

TODAY = dt.date(2026, 12, 22)


def test_every_row_is_read_and_has_its_own_reference() -> None:
    rows = current_account_rows(TODAY) + savings_account_rows(TODAY)

    assert all(to_bank_row(row) for row in rows)
    references = [row["entry_reference"] for row in rows]
    assert len(references) == len(set(references))


def test_the_past_is_the_same_a_week_later() -> None:
    def booked(today: dt.date) -> dict[str, object]:
        rows = current_account_rows(today)
        return {row["entry_reference"]: row for row in rows if row["status"] == "BOOK"}

    before, after = booked(TODAY), booked(TODAY + dt.timedelta(days=7))

    shared = before.keys() & after.keys()
    assert len(shared) > 80
    assert all(before[reference] == after[reference] for reference in shared)


def test_each_transfer_to_savings_has_its_other_half() -> None:
    out = [r for r in current_account_rows(TODAY) if "savings-out" in r["entry_reference"]]
    into = savings_account_rows(TODAY)

    assert len(out) == len(into) == 3
    assert [r["transaction_date"] for r in out] == [r["transaction_date"] for r in into]
    assert {r["credit_debit_indicator"] for r in into} == {"CRDT"}
