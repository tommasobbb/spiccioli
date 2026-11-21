"""The connection flow through HTTP, with the fake provider."""

from urllib.parse import parse_qs, urlparse

from fastapi.testclient import TestClient

from spiccioli.api.deps import get_now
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


def test_full_flow_connect_list_sync(client: TestClient, provider: FakeProvider) -> None:
    provider.transactions[FAKE_ACCOUNT.uid] = [
        sample_row("r1", "32.10", NOW.date(), "Esselunga"),
        sample_row("r2", "1500", NOW.date(), "Stipendio", credit=True),
    ]

    connection_id = connect(client)

    [connection] = client.get("/v1/connections").json()
    assert connection["status"] == "active"
    assert connection["consent"] == "active"
    [account] = client.get("/v1/accounts").json()
    assert account["name"] == FAKE_ACCOUNT.product
    movements = client.get("/v1/movements").json()
    assert sorted(m["amount"] for m in movements["items"]) == ["-32.10", "1500.00"]
    assert movements["next_cursor"] is None

    run = client.post(f"/v1/connections/{connection_id}/sync").json()
    assert run["outcome"] == "success"
    assert run["new_movements"] == 0


def test_movements_are_paginated(client: TestClient, provider: FakeProvider) -> None:
    provider.transactions[FAKE_ACCOUNT.uid] = [
        sample_row(f"r{i}", f"{i}.00", NOW.date(), f"Spesa {i}") for i in range(1, 6)
    ]
    connect(client)

    first = client.get("/v1/movements", params={"limit": 3}).json()
    second = client.get("/v1/movements", params={"limit": 3, "cursor": first["next_cursor"]}).json()

    ids = [m["id"] for m in first["items"] + second["items"]]
    assert len(ids) == len(set(ids)) == 5
    assert second["next_cursor"] is None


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
    assert client.get("/v1/accounts").json() == []
    assert client.get("/v1/movements").json()["items"] == []
    assert not provider.session_valid


def test_reauthorize_returns_a_new_url(client: TestClient) -> None:
    connection_id = connect(client)

    response = client.post(f"/v1/connections/{connection_id}/reauthorize")

    assert response.status_code == 200
    assert "state=" in response.json()["authorization_url"]
