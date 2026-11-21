"""GET /v1/changes: the device sync contract."""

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
