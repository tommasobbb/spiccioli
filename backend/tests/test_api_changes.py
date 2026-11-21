"""GET /v1/changes: the device sync contract."""

from uuid import uuid7

from fastapi.testclient import TestClient

from spiccioli.domain.account import BalanceType
from spiccioli.domain.money import Money
from spiccioli.providers.base import ProviderBalance
from spiccioli.providers.fake import FAKE_ACCOUNT, FakeProvider, sample_row
from tests.conftest import NOW
from tests.test_api_connections import connect


def test_a_new_device_downloads_everything_from_zero(
    client: TestClient, provider: FakeProvider
) -> None:
    provider.transactions[FAKE_ACCOUNT.uid] = [sample_row("r1", "32.10", NOW.date(), "Esselunga")]
    provider.balances[FAKE_ACCOUNT.uid] = [
        ProviderBalance(Money.parse("1234.56", "EUR"), BalanceType.BOOKED)
    ]
    connect(client)

    changes = client.get("/v1/changes", params={"since": 0}).json()

    assert changes["has_more"] is False
    [connection] = changes["connections"]
    assert "encrypted_session" not in connection
    assert "auth_state" not in connection
    [account] = changes["accounts"]
    [movement] = changes["movements"]
    assert movement["account_id"] == account["id"]
    assert movement["amount"] == "-32.10"
    assert movement["base_amount"] == "-32.10"
    assert movement["base_currency"] == "EUR"
    [split] = movement["splits"]
    assert split["amount"] == "-32.10"
    assert split["kind"] is None
    [balance] = changes["balances"]
    assert balance["amount"] == "1234.56"


def test_asking_again_from_until_returns_nothing(
    client: TestClient, provider: FakeProvider
) -> None:
    connect(client)
    until = client.get("/v1/changes").json()["until"]

    again = client.get("/v1/changes", params={"since": until}).json()

    assert again["until"] == until
    assert again["movements"] == []
    assert again["accounts"] == []


def test_a_device_edits_and_the_next_pull_brings_it_back(
    client: TestClient, provider: FakeProvider
) -> None:
    provider.transactions[FAKE_ACCOUNT.uid] = [sample_row("r1", "32.10", NOW.date(), "Esselunga")]
    connect(client)
    first = client.get("/v1/changes").json()
    [movement] = first["movements"]

    pushed = client.post(
        "/v1/changes",
        json={
            "mutations": [
                {
                    "type": "set_title",
                    "id": str(uuid7()),
                    "movement_id": movement["id"],
                    "title": "Spesa",
                },
                {
                    "type": "replace_splits",
                    "id": str(uuid7()),
                    "movement_id": movement["id"],
                    "base_splits_version": movement["splits_version"],
                    "splits": [
                        {
                            "id": str(uuid7()),
                            "amount": "-30.00",
                            "kind": "expense",
                            "classified_by": "user",
                        },
                        {
                            "id": str(uuid7()),
                            "amount": "-2.10",
                            "kind": "expense",
                            "classified_by": "user",
                        },
                    ],
                },
            ]
        },
    ).json()
    after = client.get("/v1/changes", params={"since": first["until"]}).json()

    assert [r["outcome"] for r in pushed["results"]] == ["applied", "applied"]
    [edited] = after["movements"]
    assert edited["title"] == "Spesa"
    assert sorted(s["amount"] for s in edited["splits"]) == ["-2.10", "-30.00"]
    assert edited["splits_version"] == pushed["results"][1]["splits_version"]


def test_a_left_out_title_or_kind_means_none(client: TestClient, provider: FakeProvider) -> None:
    """The Swift client leaves out keys whose value is nil."""
    provider.transactions[FAKE_ACCOUNT.uid] = [sample_row("r1", "32.10", NOW.date(), "Esselunga")]
    connect(client)
    [movement] = client.get("/v1/changes").json()["movements"]
    split = {"id": str(uuid7()), "amount": "-32.10", "classified_by": "user"}

    pushed = client.post(
        "/v1/changes",
        json={
            "mutations": [
                {"type": "set_title", "id": str(uuid7()), "movement_id": movement["id"]},
                {
                    "type": "replace_splits",
                    "id": str(uuid7()),
                    "movement_id": movement["id"],
                    "base_splits_version": movement["splits_version"],
                    "splits": [split],
                },
            ]
        },
    )

    assert pushed.status_code == 200
    assert [r["outcome"] for r in pushed.json()["results"]] == ["applied", "applied"]


def test_a_numeric_amount_is_refused(client: TestClient) -> None:
    response = client.post(
        "/v1/changes",
        json={
            "mutations": [
                {
                    "type": "replace_splits",
                    "id": str(uuid7()),
                    "movement_id": str(uuid7()),
                    "base_splits_version": 1,
                    "splits": [
                        {"id": str(uuid7()), "amount": -1.2, "kind": None, "classified_by": "user"}
                    ],
                }
            ]
        },
    )

    assert response.status_code == 422
