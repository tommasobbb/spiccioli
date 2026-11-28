"""In-memory provider for tests and offline development (BANK_PROVIDER=fake).

Rows are kept in Enable Banking's JSON shape and read through the real importer,
so the mapping is exercised too. Tests change `transactions` between syncs to
replay what banks do: late bookings, enriched descriptions, cancelled holds.
"""

import datetime as dt
from collections.abc import Callable
from typing import Any

from spiccioli.domain.account import AccountType, BalanceType
from spiccioli.domain.money import Money
from spiccioli.importers import MalformedRowError
from spiccioli.importers.enable_banking import to_bank_row
from spiccioli.providers.base import (
    Grant,
    Institution,
    ProviderAccount,
    ProviderBalance,
    PsuContext,
    PsuHeadersRefusedError,
    SessionExpiredError,
    TransactionPage,
)

FAKE_ACCOUNT = ProviderAccount(
    uid="fake-uid-current",
    identification_hash="fake-hash-current",
    product="Conto corrente",
    type=AccountType.CURRENT,
    currency="EUR",
)


def _utc_now() -> dt.datetime:
    return dt.datetime.now(dt.UTC)


class FakeProvider:
    name = "fake"

    def __init__(
        self,
        accounts: list[ProviderAccount] | None = None,
        now: Callable[[], dt.datetime] = _utc_now,
        consent_url: str = "https://fake-bank.invalid/authorize",
    ) -> None:
        self.accounts = accounts or [FAKE_ACCOUNT]
        self.transactions: dict[str, list[dict[str, Any]]] = {a.uid: [] for a in self.accounts}
        self.balances: dict[str, list[ProviderBalance]] = {a.uid: [] for a in self.accounts}
        self.session_valid = True
        self.fetch_count = 0
        self.psu_seen: list[PsuContext | None] = []  # per fetch_transactions call, in order
        self.refuse_psu = False  # replay a bank that refuses the PSU headers
        self._now = now
        self._consent_url = consent_url
        self._session_counter = 0

    @classmethod
    def with_sample_data(cls, consent_url: str) -> FakeProvider:
        """`consent_url` is where "giving consent" lands: point it at our own callback."""
        provider = cls(consent_url=consent_url)
        today = dt.datetime.now(dt.UTC).date()
        provider.transactions[FAKE_ACCOUNT.uid] = [
            sample_row("fake-1", "3.20", today - dt.timedelta(days=1), "Bar Centrale"),
            sample_row("fake-2", "54.80", today - dt.timedelta(days=2), "Esselunga Milano"),
            sample_row("fake-3", "1850.00", today - dt.timedelta(days=3), "Stipendio", credit=True),
            sample_row("fake-4", "12.00", today, "Cinema Anteo", status="PDNG"),
            sample_row("fake-5", "200.00", today - dt.timedelta(days=1), "Prelievo Bancomat"),
        ]
        provider.balances[FAKE_ACCOUNT.uid] = [
            ProviderBalance(Money.parse("2340.55", "EUR"), BalanceType.BOOKED)
        ]
        return provider

    def list_institutions(self, country: str) -> list[Institution]:
        return [Institution(name="Fake Bank", country=country)]

    def start_authorization(
        self, *, institution: str, country: str, state: str, valid_until: dt.datetime
    ) -> str:
        # Consent is given instantly: the browser goes straight back with a code.
        return f"{self._consent_url}?state={state}&code=fake-code"

    def complete_authorization(self, code: str) -> Grant:
        self._session_counter += 1
        self.session_valid = True
        return Grant(
            session_id=f"fake-session-{self._session_counter}",
            expires_at=self._now() + dt.timedelta(days=180),
            accounts=list(self.accounts),
        )

    def fetch_balances(
        self, session_id: str, account_uid: str, psu: PsuContext | None = None
    ) -> list[ProviderBalance]:
        self._check_session()
        self._check_psu(psu)
        return list(self.balances.get(account_uid, []))

    def fetch_transactions(
        self, session_id: str, account_uid: str, date_from: dt.date, psu: PsuContext | None = None
    ) -> TransactionPage:
        self._check_session()
        self.psu_seen.append(psu)
        self._check_psu(psu)
        self.fetch_count += 1
        rows, skipped = [], 0
        for raw in self.transactions.get(account_uid, []):
            try:
                row = to_bank_row(raw)
            except MalformedRowError:
                skipped += 1
                continue
            if row.date >= date_from or row.status.value == "pending":
                rows.append(row)
        return TransactionPage(rows=rows, skipped=skipped)

    def close_session(self, session_id: str) -> None:
        self.session_valid = False

    def _check_session(self) -> None:
        if not self.session_valid:
            raise SessionExpiredError("session is no longer valid")

    def _check_psu(self, psu: PsuContext | None) -> None:
        if psu is not None and self.refuse_psu:
            raise PsuHeadersRefusedError("PSU_HEADER_NOT_PROVIDED")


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
