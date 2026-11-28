"""Enable Banking adapter against an in-process fake API (httpx.MockTransport).

Payload shapes follow what traccio saw from real banks; every value is synthetic.
"""

import datetime as dt
import json
from collections.abc import Callable
from typing import Any

import httpx
import jwt
import pytest
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import rsa

from spiccioli.domain.account import AccountType, BalanceType
from spiccioli.domain.money import Money
from spiccioli.providers.base import (
    ProviderError,
    PsuContext,
    PsuHeadersRefusedError,
    RateLimitedError,
    SessionExpiredError,
)
from spiccioli.providers.enable_banking.client import EnableBankingClient
from spiccioli.providers.enable_banking.provider import EnableBankingProvider

NOW = dt.datetime(2026, 11, 21, 12, 0, tzinfo=dt.UTC)
APP_ID = "app-123"
_KEY = rsa.generate_private_key(public_exponent=65537, key_size=2048)
PEM = _KEY.private_bytes(
    serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption()
).decode()

Handler = Callable[[httpx.Request], httpx.Response]


def provider_with(handler: Handler) -> EnableBankingProvider:
    client = EnableBankingClient(
        application_id=APP_ID,
        private_key_pem=PEM,
        base_url="https://api.test",
        transport=httpx.MockTransport(handler),
        now=lambda: NOW,
    )
    return EnableBankingProvider(client, redirect_url="https://localhost:8000/connections/callback")


def transaction(reference: str, amount: str = "5.00") -> dict[str, Any]:
    return {
        "entry_reference": reference,
        "transaction_amount": {"currency": "EUR", "amount": amount},
        "credit_debit_indicator": "DBIT",
        "status": "BOOK",
        "booking_date": "2026-11-20",
        "transaction_date": "2026-11-20",
        "remittance_information": ["Bar"],
    }


def test_every_request_carries_a_signed_jwt() -> None:
    seen: list[httpx.Request] = []

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(request)
        return httpx.Response(200, json={"aspsps": [{"name": "Banca Test", "country": "IT"}]})

    [institution] = provider_with(handler).list_institutions("IT")

    assert institution.name == "Banca Test"
    token = seen[0].headers["Authorization"].removeprefix("Bearer ")
    assert jwt.get_unverified_header(token)["kid"] == APP_ID
    claims = jwt.decode(
        token,
        _KEY.public_key(),
        algorithms=["RS256"],
        audience="api.enablebanking.com",
        options={"verify_exp": False, "verify_iat": False},  # signed at the test's fixed NOW
    )
    assert claims["iss"] == "enablebanking.com"
    assert claims["exp"] - claims["iat"] == 3600


def test_start_authorization_sends_consent_request() -> None:
    bodies: list[dict[str, Any]] = []

    def handler(request: httpx.Request) -> httpx.Response:
        bodies.append(json.loads(request.content))
        return httpx.Response(200, json={"url": "https://bank.test/sca", "authorization_id": "a"})

    url = provider_with(handler).start_authorization(
        institution="Banca Test", country="IT", state="xyz", valid_until=NOW
    )

    assert url == "https://bank.test/sca"
    assert bodies[0]["aspsp"] == {"name": "Banca Test", "country": "IT"}
    assert bodies[0]["state"] == "xyz"
    assert bodies[0]["psu_type"] == "personal"
    assert bodies[0]["redirect_url"].endswith("/connections/callback")


def test_complete_authorization_reads_session_and_account_details() -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        if request.url.path == "/sessions":
            return httpx.Response(
                200,
                json={
                    "session_id": "sess-1",
                    "accounts": [{"uid": "uid-1"}],
                    "access": {"valid_until": "2027-05-20T12:00:00+00:00"},
                },
            )
        assert request.url.path == "/accounts/uid-1/details"
        return httpx.Response(
            200,
            json={
                "uid": "uid-1",
                "identification_hash": "hash-1",
                "cash_account_type": "CARD",
                "currency": "EUR",
                "product": "Carta",
                "name": "HOLDER NAME",
            },
        )

    grant = provider_with(handler).complete_authorization("code-1")

    assert grant.session_id == "sess-1"
    assert grant.expires_at == dt.datetime(2027, 5, 20, 12, tzinfo=dt.UTC)
    [account] = grant.accounts
    assert (account.uid, account.identification_hash) == ("uid-1", "hash-1")
    assert account.type is AccountType.CARD
    assert account.product == "Carta"  # the product, never the holder's name


def test_holder_name_is_never_used_as_the_account_name() -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        if request.url.path == "/sessions":
            return httpx.Response(
                200,
                json={
                    "session_id": "sess-1",
                    "accounts": [{"uid": "uid-1"}],
                    "access": {"valid_until": "2027-05-20T12:00:00+00:00"},
                },
            )
        # Revolut's shape: no product, the holder in `name`
        return httpx.Response(
            200,
            json={"uid": "uid-1", "identification_hash": "hash-1", "name": "HOLDER NAME"},
        )

    [account] = provider_with(handler).complete_authorization("code-1").accounts

    assert account.product is None


def test_a_product_that_is_only_the_holder_name_is_no_product() -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        if request.url.path == "/sessions":
            return httpx.Response(
                200,
                json={
                    "session_id": "sess-1",
                    "accounts": [{"uid": "uid-1"}],
                    "access": {"valid_until": "2027-05-20T12:00:00+00:00"},
                },
            )
        # What Revolut sent in production: the holder as the product too
        return httpx.Response(
            200,
            json={
                "uid": "uid-1",
                "identification_hash": "hash-1",
                "product": "Holder Name",
                "name": "HOLDER NAME",
            },
        )

    [account] = provider_with(handler).complete_authorization("code-1").accounts

    assert account.product is None


def test_transactions_follow_continuation_keys() -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        assert request.url.params["date_from"] == "2026-11-14"
        if request.url.params.get("continuation_key") == "page-2":
            return httpx.Response(200, json={"transactions": [transaction("r2")]})
        return httpx.Response(
            200, json={"transactions": [transaction("r1")], "continuation_key": "page-2"}
        )

    page = provider_with(handler).fetch_transactions("sess", "uid-1", dt.date(2026, 11, 14))

    assert [row.entry_reference for row in page.rows] == ["r1", "r2"]


def test_repeated_continuation_key_stops_instead_of_looping() -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(200, json={"transactions": [], "continuation_key": "same"})

    with pytest.raises(ProviderError, match="same page twice"):
        provider_with(handler).fetch_transactions("sess", "uid-1", dt.date(2026, 11, 14))


def test_unreadable_rows_are_skipped_and_counted() -> None:
    broken = transaction("bad") | {"status": "WEIRD"}

    def handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(200, json={"transactions": [transaction("ok"), broken]})

    page = provider_with(handler).fetch_transactions("sess", "uid-1", dt.date(2026, 11, 14))

    assert len(page.rows) == 1
    assert page.skipped == 1


def test_balances_pick_the_best_booked_and_available() -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(
            200,
            json={
                "balances": [
                    {
                        "balance_type": "CLBD",
                        "balance_amount": {"amount": "10.00", "currency": "EUR"},
                    },
                    {
                        "balance_type": "ITBD",
                        "balance_amount": {"amount": "12.00", "currency": "EUR"},
                    },
                    {
                        "balance_type": "ITAV",
                        "balance_amount": {"amount": "9.50", "currency": "EUR"},
                    },
                ]
            },
        )

    balances = provider_with(handler).fetch_balances("sess", "uid-1")

    assert {(b.balance_type, b.amount) for b in balances} == {
        (BalanceType.BOOKED, Money.parse("12.00", "EUR")),
        (BalanceType.AVAILABLE, Money.parse("9.50", "EUR")),
    }


@pytest.mark.parametrize(
    ("status", "body", "expected"),
    [
        (429, {"error": "ASPSP_RATE_LIMIT_EXCEEDED"}, RateLimitedError),
        (422, {"error": "EXPIRED_SESSION"}, SessionExpiredError),
        (401, {}, SessionExpiredError),
        (500, {"error": "ASPSP_ERROR"}, ProviderError),
        (422, {"error": "PSU_HEADER_NOT_PROVIDED"}, PsuHeadersRefusedError),
        (422, {"error": "PSU_HEADER_INVALID"}, PsuHeadersRefusedError),
    ],
)
def test_errors_are_classified(
    status: int, body: dict[str, str], expected: type[ProviderError]
) -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(status, json=body)

    with pytest.raises(expected):
        provider_with(handler).fetch_balances("sess", "uid-1")


def test_psu_headers_are_sent_only_when_the_user_is_present() -> None:
    seen: list[httpx.Request] = []

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(request)
        if request.url.path.endswith("/balances"):
            return httpx.Response(200, json={"balances": []})
        return httpx.Response(200, json={"transactions": []})

    provider = provider_with(handler)
    psu = PsuContext(ip="203.0.113.7", user_agent="Spiccioli/1")
    provider.fetch_transactions("sess", "uid-1", NOW.date(), psu)
    provider.fetch_balances("sess", "uid-1", psu)
    provider.fetch_transactions("sess", "uid-1", NOW.date())

    present, balances, absent = seen
    for request in (present, balances):
        assert request.headers["Psu-Ip-Address"] == "203.0.113.7"
        assert request.headers["Psu-User-Agent"] == "Spiccioli/1"
    assert "Psu-Ip-Address" not in absent.headers
    assert "Psu-User-Agent" not in absent.headers


def test_error_messages_contain_no_session_or_account_ids() -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(500, json={"error": "ASPSP_ERROR", "message": "uid-SECRET failed"})

    with pytest.raises(ProviderError) as error:
        provider_with(handler).fetch_transactions("sess-SECRET", "uid-SECRET", NOW.date())

    assert "SECRET" not in str(error.value)


def test_network_failure_is_a_provider_error() -> None:
    def handler(request: httpx.Request) -> httpx.Response:
        raise httpx.ConnectError("boom")

    with pytest.raises(ProviderError):
        provider_with(handler).list_institutions("IT")
