"""The connection flow through HTTP, with the fake provider."""

import datetime as dt
import logging
from urllib.parse import parse_qs, urlparse

import pytest
from fastapi.testclient import TestClient

from spiccioli.api.deps import get_now
from spiccioli.providers.base import ProviderError, PsuContext
from spiccioli.providers.fake import FAKE_ACCOUNT, FakeProvider, sample_row
from tests.conftest import NOW


def connect(client: TestClient) -> str:
    client.app.dependency_overrides[get_now] = lambda: NOW  # type: ignore[attr-defined]
    response = client.post("/v1/connections", json={"institution": "Fake Bank", "country": "it"})
    assert response.status_code == 201
    url = response.json()["authorization_url"]
    state = parse_qs(urlparse(url).query)["state"][0]
    callback = client.get("/connections/callback", params={"state": state, "code": "ok"})
    assert callback.status_code == 200
    assert "collegata" in callback.text
    connection_id: str = response.json()["connection_id"]
    return connection_id


def two_minutes_later(client: TestClient) -> None:
    """Pull to refresh waits a minute after the sync that follows connecting."""
    later = NOW + dt.timedelta(minutes=2)
    client.app.dependency_overrides[get_now] = lambda: later  # type: ignore[attr-defined]


def bank_accounts(client: TestClient) -> list[dict[str, object]]:
    """The cash account is always there: leave it out."""
    return [a for a in client.get("/v1/accounts").json() if a["connection_id"] is not None]


def test_full_flow_connect_list_sync(client: TestClient, provider: FakeProvider) -> None:
    provider.transactions[FAKE_ACCOUNT.uid] = [
        sample_row("r1", "32.10", NOW.date(), "Esselunga"),
        sample_row("r2", "1500", NOW.date(), "Stipendio", credit=True),
    ]

    connection_id = connect(client)

    [connection] = client.get("/v1/connections").json()
    assert connection["status"] == "active"
    assert connection["consent"] == "active"
    [account] = bank_accounts(client)
    assert account["name"] == FAKE_ACCOUNT.product
    movements = client.get("/v1/changes").json()["movements"]
    assert sorted(m["amount"] for m in movements) == ["-32.10", "1500.00"]

    two_minutes_later(client)
    run = client.post(f"/v1/connections/{connection_id}/sync").json()
    assert run["outcome"] == "success"
    assert run["new_movements"] == 0


@pytest.mark.parametrize(
    ("headers", "ip"),
    [
        ({"X-Forwarded-For": "203.0.113.7, 10.0.0.1"}, "203.0.113.7"),
        ({"Fly-Client-IP": "198.51.100.2", "X-Forwarded-For": "203.0.113.7"}, "198.51.100.2"),
        ({}, "testclient"),  # the socket's peer, as TestClient names it
    ],
)
def test_pull_to_refresh_sends_the_user_ip_and_agent_to_the_bank(
    client: TestClient, provider: FakeProvider, headers: dict[str, str], ip: str
) -> None:
    connection_id = connect(client)
    two_minutes_later(client)

    response = client.post(
        f"/v1/connections/{connection_id}/sync", headers=headers | {"User-Agent": "Spiccioli/1"}
    )

    assert response.json()["outcome"] == "success"
    assert provider.psu_seen[-1] == PsuContext(ip=ip, user_agent="Spiccioli/1")


def test_unknown_state_says_the_link_was_already_used(client: TestClient) -> None:
    response = client.get("/connections/callback", params={"state": "nope", "code": "x"})

    assert response.status_code == 400
    assert "già usato" in response.text


def test_reloading_the_page_after_connecting_does_not_say_it_failed(client: TestClient) -> None:
    client.app.dependency_overrides[get_now] = lambda: NOW  # type: ignore[attr-defined]
    url = client.post("/v1/connections", json={"institution": "Fake Bank"}).json()[
        "authorization_url"
    ]
    params = parse_qs(urlparse(url).query)
    callback = {"state": params["state"][0], "code": "ok"}
    assert "collegata" in client.get("/connections/callback", params=callback).text

    reload = client.get("/connections/callback", params=callback)

    assert "non riuscito" not in reload.text
    assert "tutto a posto" in reload.text


def test_bank_refusal_shows_a_failure_page(client: TestClient) -> None:
    client.app.dependency_overrides[get_now] = lambda: NOW  # type: ignore[attr-defined]
    url = client.post("/v1/connections", json={"institution": "Fake Bank"}).json()[
        "authorization_url"
    ]
    state = parse_qs(urlparse(url).query)["state"][0]

    response = client.get(
        "/connections/callback", params={"state": state, "error": "access_denied"}
    )

    assert response.status_code == 400


def test_unknown_connection_is_404(client: TestClient) -> None:
    response = client.post("/v1/connections/0190f5d6-0000-7000-8000-000000000000/sync")

    assert response.status_code == 404
    assert response.json()["error"] == "not_found"


def test_disconnect_with_purge_hides_accounts_and_movements(
    client: TestClient, provider: FakeProvider
) -> None:
    provider.transactions[FAKE_ACCOUNT.uid] = [sample_row("r1", "5.00", NOW.date(), "Bar")]
    connection_id = connect(client)

    response = client.delete(f"/v1/connections/{connection_id}", params={"purge": "true"})

    assert response.status_code == 204
    assert client.get("/v1/connections").json() == []
    assert bank_accounts(client) == []
    movements = client.get("/v1/changes").json()["movements"]
    [movement] = movements
    assert movement["deleted_at"] is not None
    assert not provider.session_valid


def test_reauthorize_returns_a_new_url(client: TestClient) -> None:
    connection_id = connect(client)

    response = client.post(f"/v1/connections/{connection_id}/reauthorize")

    assert response.status_code == 200
    assert "state=" in response.json()["authorization_url"]


def test_bank_failure_is_logged_with_its_code(
    client: TestClient,
    provider: FakeProvider,
    monkeypatch: pytest.MonkeyPatch,
    caplog: pytest.LogCaptureFixture,
) -> None:
    def refuse(**_: object) -> str:
        raise ProviderError("Enable Banking returned 422 REDIRECT_URI_NOT_ALLOWED")

    monkeypatch.setattr(provider, "start_authorization", refuse)

    with caplog.at_level(logging.WARNING, logger="spiccioli.api.errors"):
        response = client.post("/v1/connections", json={"institution": "Fake Bank"})

    assert response.status_code == 502
    assert response.json()["error"] == "bank_unavailable"
    assert "REDIRECT_URI_NOT_ALLOWED" in caplog.text
