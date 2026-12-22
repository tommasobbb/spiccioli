"""Invented movements for the fake bank, so the app can be tried without a real one.

Every row depends only on its calendar day: restarting the API, today or next week, gives
the same past with the same references, so a new sync adds the new days and nothing twice.
"""

import datetime as dt
from typing import Any

DEMO_DAYS = 90

# (description, amount) pairs by day of the month: what comes back every month.
_MONTHLY = {
    1: ("Affitto Via dei Tigli", "650.00"),
    5: ("Palestra Movida", "39.90"),
    8: ("Bolletta Luce e Gas", "74.30"),
    12: ("Abbonamento Musica", "10.99"),
    15: ("Fibra Casa", "24.90"),
    20: ("Ricarica Telefono", "9.99"),
}
_SALARY_DAY = 10
_TRANSFER_DAY = 28

# By weekday (Monday = 0), one of the choices in turn, week after week.
_WEEKLY = {
    0: [("Bar Centrale", "2.80"), ("Bar Centrale", "3.20")],
    1: [("Supermercato Il Carrello", "34.65"), ("Supermercato Il Carrello", "41.20")],
    2: [("Farmacia San Marco", "12.40"), ("Libreria Pagina Uno", "18.50")],
    3: [("Bar Centrale", "3.20"), ("Biglietto Metro", "2.20")],
    4: [("Pizzeria Da Gino", "23.00"), ("Trattoria Al Ponte", "31.50")],
    5: [("Supermercato Il Carrello", "58.90"), ("Cinema Lux", "9.00")],
    6: [("Gelateria Polo", "4.50"), ("Treni Regionali", "14.60")],
}


def current_account_rows(today: dt.date) -> list[dict[str, Any]]:
    rows = [row for day in _days(today) for row in _day_rows(day)]
    rows.append(sample_row("fake-pending", "12.00", today, "Cinema Lux", status="PDNG"))
    return rows


def savings_account_rows(today: dt.date) -> list[dict[str, Any]]:
    """The other half of the monthly transfer: the app should suggest linking the two."""
    return [
        sample_row(f"fake-savings-{day}", "200.00", day, "Giroconto risparmi", credit=True)
        for day in _days(today)
        if day.day == _TRANSFER_DAY
    ]


def sample_row(
    entry_reference: str | None,
    amount: str,
    on: dt.date,
    description: str,
    *,
    credit: bool = False,
    status: str = "BOOK",
    currency: str = "EUR",
) -> dict[str, Any]:
    """A raw Enable Banking-shaped transaction."""
    return {
        "entry_reference": entry_reference,
        "transaction_amount": {"currency": currency, "amount": amount},
        "credit_debit_indicator": "CRDT" if credit else "DBIT",
        "status": status,
        "booking_date": on.isoformat() if status == "BOOK" else None,
        "transaction_date": on.isoformat(),
        "remittance_information": [description],
    }


def _days(today: dt.date) -> list[dt.date]:
    """The past days, oldest first. Not today: a day is complete only when it is over."""
    return [today - dt.timedelta(days=back) for back in range(DEMO_DAYS, 0, -1)]


def _day_rows(day: dt.date) -> list[dict[str, Any]]:
    choices = _WEEKLY[day.weekday()]
    description, amount = choices[day.toordinal() // 7 % len(choices)]
    rows = [sample_row(f"fake-weekly-{day}", amount, day, description)]
    if monthly := _MONTHLY.get(day.day):
        description, amount = monthly
        rows.append(sample_row(f"fake-monthly-{day}", amount, day, description))
    if day.day == _SALARY_DAY:
        rows.append(sample_row(f"fake-salary-{day}", "1850.00", day, "Stipendio", credit=True))
    if day.day == _TRANSFER_DAY:
        rows.append(sample_row(f"fake-savings-out-{day}", "200.00", day, "Giroconto risparmi"))
    return rows
