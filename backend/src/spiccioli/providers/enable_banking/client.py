"""Thin HTTP client for the Enable Banking API: authentication, errors, pagination.

Returns raw JSON; turning it into domain objects is the provider's job.
"""

import datetime as dt
from collections.abc import Callable, Iterator, Mapping
from typing import Any, cast

import httpx

from spiccioli.providers.base import (
    ProviderError,
    PsuContext,
    PsuHeadersRefusedError,
    RateLimitedError,
    SessionExpiredError,
)
from spiccioli.providers.enable_banking.auth import bearer_token

TIMEOUT = httpx.Timeout(30.0, connect=10.0)  # banks behind the aggregator can be slow
# All the PSU headers a bank requires (GET /aspsps lists them) or none: else these codes.
_PSU_REFUSED = {"PSU_HEADER_NOT_PROVIDED", "PSU_HEADER_INVALID"}


class EnableBankingClient:
    def __init__(
        self,
        *,
        application_id: str,
        private_key_pem: str,
        base_url: str,
        transport: httpx.BaseTransport | None = None,
        now: Callable[[], dt.datetime] = lambda: dt.datetime.now(dt.UTC),
    ) -> None:
        self._application_id = application_id
        self._private_key_pem = private_key_pem
        self._now = now
        self._http = httpx.Client(base_url=base_url, transport=transport, timeout=TIMEOUT)

    def list_aspsps(self, country: str) -> list[dict[str, Any]]:
        body = self._request("GET", "/aspsps", params={"country": country})
        return cast(list[dict[str, Any]], body.get("aspsps", []))

    def start_authorization(self, payload: Mapping[str, Any]) -> dict[str, Any]:
        return self._request("POST", "/auth", json=payload)

    def create_session(self, code: str) -> dict[str, Any]:
        return self._request("POST", "/sessions", json={"code": code})

    def get_session(self, session_id: str) -> dict[str, Any]:
        return self._request("GET", f"/sessions/{session_id}")

    def delete_session(self, session_id: str) -> None:
        self._request("DELETE", f"/sessions/{session_id}", parse=False)

    def account_details(self, account_uid: str) -> dict[str, Any]:
        return self._request("GET", f"/accounts/{account_uid}/details")

    def account_balances(
        self, account_uid: str, *, psu: PsuContext | None = None
    ) -> list[dict[str, Any]]:
        body = self._request("GET", f"/accounts/{account_uid}/balances", psu=psu)
        return cast(list[dict[str, Any]], body.get("balances", []))

    def account_transactions(
        self, account_uid: str, date_from: dt.date, *, psu: PsuContext | None = None
    ) -> Iterator[dict[str, Any]]:
        """Every transaction since `date_from`, following `continuation_key` pages."""
        params = {"date_from": date_from.isoformat()}
        seen_keys: set[str] = set()
        while True:
            body = self._request(
                "GET", f"/accounts/{account_uid}/transactions", params=params, psu=psu
            )
            yield from body.get("transactions", [])
            key = body.get("continuation_key")
            if not key:
                return
            if key in seen_keys:
                raise ProviderError("Enable Banking returned the same page twice")
            seen_keys.add(key)
            params = {"date_from": date_from.isoformat(), "continuation_key": key}

    def _request(
        self,
        method: str,
        url: str,
        *,
        params: Mapping[str, str] | None = None,
        json: Mapping[str, Any] | None = None,
        parse: bool = True,
        psu: PsuContext | None = None,
    ) -> dict[str, Any]:
        token = bearer_token(self._application_id, self._private_key_pem, self._now())
        headers = {"Authorization": f"Bearer {token}"}
        if psu is not None:  # the user is present: this read does not count toward 4 a day
            headers |= {"Psu-Ip-Address": psu.ip, "Psu-User-Agent": psu.user_agent}
        try:
            response = self._http.request(method, url, params=params, json=json, headers=headers)
        except httpx.HTTPError as error:
            raise ProviderError("Enable Banking request failed") from error
        if response.is_error:
            raise _classify(response)
        return cast(dict[str, Any], response.json()) if parse else {}


def _classify(response: httpx.Response) -> ProviderError:
    """Map an error response to the right exception. Messages carry codes, never data."""
    try:
        code = str(response.json().get("error") or "")
    except ValueError:
        code = ""
    message = f"Enable Banking returned {response.status_code} {code}".strip()
    if code in _PSU_REFUSED:
        return PsuHeadersRefusedError(message)
    if response.status_code == 429 or "RATE_LIMIT" in code:
        return RateLimitedError(message)
    if "SESSION" in code or response.status_code == 401:
        return SessionExpiredError(message)
    return ProviderError(message)
