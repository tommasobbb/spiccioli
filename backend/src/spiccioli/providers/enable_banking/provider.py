"""EnableBankingProvider: the BankProvider port implemented on Enable Banking."""

import datetime as dt
import logging
from decimal import Decimal, InvalidOperation
from typing import Any

from spiccioli.config import Settings
from spiccioli.domain.account import AccountType, BalanceType
from spiccioli.domain.money import Money
from spiccioli.importers import MalformedRowError
from spiccioli.importers.enable_banking import to_bank_row
from spiccioli.providers.base import (
    Grant,
    Institution,
    ProviderAccount,
    ProviderBalance,
    ProviderError,
    PsuContext,
    TransactionPage,
)
from spiccioli.providers.enable_banking.client import EnableBankingClient

logger = logging.getLogger(__name__)

# ISO 20022 cash account types
_ACCOUNT_TYPES = {
    "CACC": AccountType.CURRENT,
    "SVGS": AccountType.SAVINGS,
    "CARD": AccountType.CARD,
    "OTHR": AccountType.WALLET,  # PayPal
}
# ISO 20022 balance types: booked (contabile) vs available (disponibile), best first
_BALANCE_TYPES = {
    BalanceType.BOOKED: ("ITBD", "CLBD", "OPBD", "PRCD"),
    BalanceType.AVAILABLE: ("ITAV", "CLAV", "XPCD", "OPAV"),
}


class EnableBankingProvider:
    name = "enable_banking"

    def __init__(self, client: EnableBankingClient, redirect_url: str) -> None:
        self._client = client
        self._redirect_url = redirect_url

    @classmethod
    def from_settings(cls, settings: Settings) -> EnableBankingProvider:
        if not settings.enable_banking_application_id:
            raise ValueError("ENABLE_BANKING_APPLICATION_ID is not set")
        if settings.enable_banking_private_key_pem:
            pem = settings.enable_banking_private_key_pem.get_secret_value()
        elif settings.enable_banking_private_key_path:
            pem = settings.enable_banking_private_key_path.expanduser().read_text()
        else:
            raise ValueError(
                "set ENABLE_BANKING_PRIVATE_KEY_PATH or ENABLE_BANKING_PRIVATE_KEY_PEM"
            )
        client = EnableBankingClient(
            application_id=settings.enable_banking_application_id,
            private_key_pem=pem,
            base_url=settings.enable_banking_base_url,
        )
        return cls(client, settings.enable_banking_redirect_url)

    def list_institutions(self, country: str) -> list[Institution]:
        return [
            Institution(name=a["name"], country=a.get("country", country), logo_url=a.get("logo"))
            for a in self._client.list_aspsps(country)
        ]

    def start_authorization(
        self, *, institution: str, country: str, state: str, valid_until: dt.datetime
    ) -> str:
        body = self._client.start_authorization(
            {
                "access": {"valid_until": valid_until.isoformat()},
                "aspsp": {"name": institution, "country": country},
                "state": state,
                "redirect_url": self._redirect_url,
                "psu_type": "personal",
            }
        )
        return str(body["url"])

    def complete_authorization(self, code: str) -> Grant:
        session = self._client.create_session(code)
        try:
            session_id = str(session["session_id"])
            expires_at = dt.datetime.fromisoformat(session["access"]["valid_until"])
        except (KeyError, TypeError, ValueError) as error:
            raise ProviderError("Enable Banking session response is malformed") from error
        if expires_at.tzinfo is None:
            expires_at = expires_at.replace(tzinfo=dt.UTC)
        entries = session.get("accounts") or self._client.get_session(session_id).get(
            "accounts", []
        )
        uids = [entry["uid"] if isinstance(entry, dict) else str(entry) for entry in entries]
        accounts = [self._account(uid) for uid in uids]
        return Grant(session_id=session_id, expires_at=expires_at, accounts=accounts)

    def fetch_balances(
        self, session_id: str, account_uid: str, psu: PsuContext | None = None
    ) -> list[ProviderBalance]:
        by_type = {
            raw.get("balance_type"): raw
            for raw in self._client.account_balances(account_uid, psu=psu)
        }
        balances = []
        for balance_type, codes in _BALANCE_TYPES.items():
            raw = next((by_type[c] for c in codes if c in by_type), None)
            if raw is not None and (balance := _balance(raw, balance_type)) is not None:
                balances.append(balance)
        return balances

    def fetch_transactions(
        self, session_id: str, account_uid: str, date_from: dt.date, psu: PsuContext | None = None
    ) -> TransactionPage:
        rows, skipped = [], 0
        for raw in self._client.account_transactions(account_uid, date_from, psu=psu):
            try:
                rows.append(to_bank_row(raw))
            except MalformedRowError as error:
                skipped += 1
                logger.warning("skipped an unreadable transaction: %s", error)
        return TransactionPage(rows=rows, skipped=skipped)

    def close_session(self, session_id: str) -> None:
        self._client.delete_session(session_id)

    def _account(self, uid: str) -> ProviderAccount:
        details = self._client.account_details(uid)
        identification_hash = details.get("identification_hash")
        if not identification_hash:
            raise ProviderError("Enable Banking account has no identification hash")
        account_type = _ACCOUNT_TYPES.get(details.get("cash_account_type", ""), AccountType.OTHER)
        return ProviderAccount(
            uid=uid,
            identification_hash=str(identification_hash),
            # `name` is often the account holder (Revolut): personal data, not an account name.
            # Revolut sends the holder as the product too: then there is no product.
            product=_product(details),
            type=account_type,
            currency=details.get("currency") or "EUR",
        )


def _product(details: dict[str, Any]) -> str | None:
    """The account's product ("Conto Isybank"), unless it is only the holder's name."""
    product = str(details.get("product") or "").strip()
    holder = str(details.get("name") or "").strip()
    if not product or product.casefold() == holder.casefold():
        return None
    return product


def _balance(raw: dict[str, Any], balance_type: BalanceType) -> ProviderBalance | None:
    try:
        amount = raw["balance_amount"]
        money = Money(Decimal(amount["amount"]), amount["currency"])
    except KeyError, TypeError, InvalidOperation, ValueError:
        logger.warning("skipped an unreadable balance")
        return None
    observed_at = None
    if stamp := raw.get("last_change_date_time"):
        try:
            observed_at = dt.datetime.fromisoformat(stamp)
        except ValueError:
            observed_at = None
    if observed_at is not None and observed_at.tzinfo is None:
        observed_at = observed_at.replace(tzinfo=dt.UTC)
    return ProviderBalance(amount=money, balance_type=balance_type, observed_at=observed_at)
