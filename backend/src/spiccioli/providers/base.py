"""The BankProvider port: what the rest of the app needs from a bank aggregator.

Enable Banking today, maybe Fabrick tomorrow, a fake one for tests and offline
development. Services depend on this Protocol, never on a concrete provider.
"""

import datetime as dt
from dataclasses import dataclass, field
from typing import Protocol

from spiccioli.domain.account import AccountType, BalanceType
from spiccioli.domain.bank_row import BankRow
from spiccioli.domain.money import Money


class ProviderError(Exception):
    """A provider call failed. Messages never contain bank data or secrets."""


class SessionExpiredError(ProviderError):
    """The bank no longer accepts the session: the user must authorize again."""


class RateLimitedError(ProviderError):
    """The bank or the aggregator refused the call for too many requests."""


class PsuHeadersRefusedError(ProviderError):
    """The bank refused the headers that say the user is present: it requires others we don't
    send, or a value is invalid (a private IP in local development). Retry without them."""


@dataclass(frozen=True, slots=True)
class PsuContext:
    """The user is in the app right now (pull to refresh). Sent to the bank, a fetch with it
    does not count toward the 4 a day PSD2 allows without the user (the PSU)."""

    ip: str
    user_agent: str


@dataclass(frozen=True, slots=True)
class Institution:
    name: str
    country: str
    logo_url: str | None = None


@dataclass(frozen=True, slots=True)
class ProviderAccount:
    uid: str  # the provider's handle; changes at every authorization
    identification_hash: str  # stable across authorizations
    product: str | None  # the bank's product name ("Conto Isybank"); never the holder's name
    type: AccountType
    currency: str


@dataclass(frozen=True, slots=True)
class Grant:
    """The result of a completed authorization."""

    session_id: str
    expires_at: dt.datetime
    accounts: list[ProviderAccount]


@dataclass(frozen=True, slots=True)
class ProviderBalance:
    amount: Money
    balance_type: BalanceType
    observed_at: dt.datetime | None = None


@dataclass(frozen=True, slots=True)
class TransactionPage:
    rows: list[BankRow]
    skipped: int = 0  # malformed rows the provider could not read
    extra: dict[str, int] = field(default_factory=dict)


class BankProvider(Protocol):
    name: str

    def list_institutions(self, country: str) -> list[Institution]: ...

    def start_authorization(
        self, *, institution: str, country: str, state: str, valid_until: dt.datetime
    ) -> str:
        """Return the URL where the user authorizes access at the bank."""
        ...

    def complete_authorization(self, code: str) -> Grant: ...

    def fetch_balances(
        self, session_id: str, account_uid: str, psu: PsuContext | None = None
    ) -> list[ProviderBalance]: ...

    def fetch_transactions(
        self, session_id: str, account_uid: str, date_from: dt.date, psu: PsuContext | None = None
    ) -> TransactionPage:
        """`psu` only when the user is present; raises PsuHeadersRefusedError if the bank
        refuses it."""
        ...

    def close_session(self, session_id: str) -> None: ...
