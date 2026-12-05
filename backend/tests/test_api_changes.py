"""GET /v1/changes: the device sync contract."""

from uuid import UUID, uuid7

import pytest
from fastapi.testclient import TestClient

from spiccioli.domain.account import BalanceType
from spiccioli.domain.categories import DEFAULT_CATEGORIES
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
    [cash, account] = sorted(changes["accounts"], key=lambda a: a["connection_id"] is not None)
    assert (cash["key"], cash["name"], cash["feed"]) == ("cash", None, "manual")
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


def test_a_bank_account_is_renamed_and_the_next_pull_brings_it_back(
    client: TestClient,
) -> None:
    connect(client)
    first = client.get("/v1/changes").json()
    [account] = [a for a in first["accounts"] if a["feed"] == "bank"]

    pushed = client.post(
        "/v1/changes",
        json={
            "mutations": [
                {
                    "type": "rename_account",
                    "id": str(uuid7()),
                    "account_id": account["id"],
                    "name": "Revolut CHF",
                }
            ]
        },
    ).json()
    after = client.get("/v1/changes", params={"since": first["until"]}).json()

    assert [r["outcome"] for r in pushed["results"]] == ["applied"]
    assert [a["name"] for a in after["accounts"]] == ["Revolut CHF"]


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


def test_a_new_device_receives_the_default_categories(client: TestClient) -> None:
    categories = client.get("/v1/changes").json()["categories"]

    by_key = {c["key"]: c for c in categories}
    assert len(by_key) == len(DEFAULT_CATEGORIES)
    assert by_key["fuel"]["parent_id"] == by_key["transport"]["id"]
    assert by_key["salary"]["kind"] == "income"
    assert by_key["groceries"]["name"] is None


def test_a_device_creates_a_category_and_classifies_with_it(
    client: TestClient, provider: FakeProvider
) -> None:
    provider.transactions[FAKE_ACCOUNT.uid] = [sample_row("r1", "32.10", NOW.date(), "Esselunga")]
    connect(client)
    first = client.get("/v1/changes").json()
    [movement] = first["movements"]
    eating_out = next(c for c in first["categories"] if c["key"] == "eating_out")
    pizza = str(uuid7())

    pushed = client.post(
        "/v1/changes",
        json={
            "mutations": [
                {
                    "type": "upsert_category",
                    "id": str(uuid7()),
                    "category_id": pizza,
                    "parent_id": eating_out["id"],
                    "kind": "expense",
                    "name": "Pizza",
                    "position": 0,
                    "archived": False,
                },
                {
                    "type": "replace_splits",
                    "id": str(uuid7()),
                    "movement_id": movement["id"],
                    "base_splits_version": movement["splits_version"],
                    "splits": [
                        {
                            "id": movement["splits"][0]["id"],
                            "amount": "-32.10",
                            "kind": "expense",
                            "classified_by": "user",
                            "category_id": pizza,
                        }
                    ],
                },
            ]
        },
    ).json()
    after = client.get("/v1/changes", params={"since": first["until"]}).json()

    assert [r["outcome"] for r in pushed["results"]] == ["applied", "applied"]
    [category] = after["categories"]
    assert (category["id"], category["name"], category["key"]) == (pizza, "Pizza", None)
    [split] = after["movements"][0]["splits"]
    assert split["category_id"] == pizza


def test_a_left_out_parent_and_name_are_none(client: TestClient) -> None:
    """A default category moved to the top level keeps its translated name."""
    home = next(c for c in client.get("/v1/changes").json()["categories"] if c["key"])
    pushed = client.post(
        "/v1/changes",
        json={
            "mutations": [
                {
                    "type": "upsert_category",
                    "id": str(uuid7()),
                    "category_id": home["id"],
                    "kind": home["kind"],
                    "position": 7,
                    "archived": True,
                }
            ]
        },
    ).json()

    assert [r["outcome"] for r in pushed["results"]] == ["applied"]


def _upsert_look(category: dict[str, object], **look: str) -> dict[str, object]:
    return {
        "type": "upsert_category",
        "id": str(uuid7()),
        "category_id": category["id"],
        "kind": category["kind"],
        "position": category["position"],
        "archived": False,
        **look,
    }


def test_a_chosen_look_syncs_and_leaving_it_out_brings_back_the_default(
    client: TestClient,
) -> None:
    first = client.get("/v1/changes").json()
    groceries = next(c for c in first["categories"] if c["key"] == "groceries")
    assert (groceries["symbol"], groceries["color"]) == (None, None)

    chosen = client.post(
        "/v1/changes",
        json={"mutations": [_upsert_look(groceries, symbol="basket", color="mint")]},
    ).json()
    after = client.get("/v1/changes", params={"since": first["until"]}).json()
    reset = client.post("/v1/changes", json={"mutations": [_upsert_look(groceries)]}).json()
    last = client.get("/v1/changes", params={"since": after["until"]}).json()

    assert [r["outcome"] for r in chosen["results"] + reset["results"]] == ["applied"] * 2
    [category] = after["categories"]
    assert (category["symbol"], category["color"]) == ("basket", "mint")
    [category] = last["categories"]
    assert (category["symbol"], category["color"]) == (None, None)


@pytest.mark.parametrize(
    "look", [{"symbol": "Cart"}, {"symbol": "cart fill"}, {"color": "#FFD9BD"}, {"color": ""}]
)
def test_a_malformed_look_is_refused(client: TestClient, look: dict[str, str]) -> None:
    groceries = next(c for c in client.get("/v1/changes").json()["categories"] if c["key"])

    response = client.post("/v1/changes", json={"mutations": [_upsert_look(groceries, **look)]})

    assert response.status_code == 422


def test_a_device_creates_a_rule_and_pulls_it_back(client: TestClient) -> None:
    rule_id = str(uuid7())
    push = client.post(
        "/v1/changes",
        json={
            "mutations": [
                {
                    "type": "upsert_rule",
                    "id": str(uuid7()),
                    "rule_id": rule_id,
                    "position": 0,
                    "text": "Bar Mario",
                    "direction": "outflow",
                    "amount_min": "1",
                    "amount_max": "3.50",
                    "kind": "expense",
                    "sure": True,
                }
            ]
        },
    )

    assert push.json()["results"][0]["outcome"] == "applied"
    [rule] = client.get("/v1/changes").json()["rules"]
    assert rule["id"] == rule_id
    assert (rule["amount_min"], rule["amount_max"]) == ("1.00", "3.50")
    assert (rule["account_id"], rule["category_id"], rule["sure"]) == (None, None, True)


def test_a_negative_rule_amount_is_refused(client: TestClient) -> None:
    mutation = {
        "type": "upsert_rule",
        "id": str(uuid7()),
        "rule_id": str(uuid7()),
        "position": 0,
        "text": "bar",
        "direction": "any",
        "amount_min": "-1",
        "kind": "expense",
        "sure": False,
    }

    response = client.post("/v1/changes", json={"mutations": [mutation]})

    assert response.status_code == 422


def test_a_device_types_a_cash_expense_and_pulls_it_back(client: TestClient) -> None:
    [cash] = client.get("/v1/changes").json()["accounts"]
    movement_id = str(uuid7())

    push = client.post(
        "/v1/changes",
        json={
            "mutations": [
                {
                    "type": "upsert_manual_movement",
                    "id": str(uuid7()),
                    "movement_id": movement_id,
                    "account_id": cash["id"],
                    "date": "2026-11-20",
                    "amount": "-2.40",
                    "counterparty": "Edicola",
                    "base_splits_version": 0,
                    "splits": [
                        {
                            "id": str(uuid7()),
                            "amount": "-2.40",
                            "kind": "expense",
                            "classified_by": "user",
                        }
                    ],
                },
                {
                    "type": "add_balance_snapshot",
                    "id": str(uuid7()),
                    "snapshot_id": str(uuid7()),
                    "account_id": cash["id"],
                    "amount": "37.60",
                    "observed_at": "2026-11-20T18:00:00Z",
                },
            ]
        },
    )

    assert [r["outcome"] for r in push.json()["results"]] == ["applied", "applied"]
    changes = client.get("/v1/changes").json()
    [movement] = changes["movements"]
    assert (movement["id"], movement["origin"], movement["review"]) == (
        movement_id,
        "manual",
        "seen",
    )
    assert movement["booking_date"] == "2026-11-20"
    [balance] = changes["balances"]
    assert balance["amount"] == "37.60"


def test_a_dismissed_suggestion_reaches_the_other_device(
    client: TestClient, provider: FakeProvider
) -> None:
    provider.transactions[FAKE_ACCOUNT.uid] = [
        sample_row("r1", "1.20", NOW.date(), "Bar"),
        sample_row("r2", "1.20", NOW.date(), "Bar"),
    ]
    connect(client)
    first = client.get("/v1/changes").json()
    a, b = sorted((m["id"] for m in first["movements"]), key=lambda i: UUID(i).int)
    suggestion = str(uuid7())

    pushed = client.post(
        "/v1/changes",
        json={
            "mutations": [
                {
                    "type": "dismiss_suggestion",
                    "id": str(uuid7()),
                    "suggestion_id": suggestion,
                    "kind": "merge",
                    "a": a,
                    "b": b,
                }
            ]
        },
    ).json()
    after = client.get("/v1/changes", params={"since": first["until"]}).json()

    assert [r["outcome"] for r in pushed["results"]] == ["applied"]
    assert after["dismissed_suggestions"] == [
        {
            "id": suggestion,
            "kind": "merge",
            "a": a,
            "b": b,
            "version": after["until"],
            "deleted_at": None,
        }
    ]


def test_an_advance_goes_up_and_comes_back_with_its_split(client: TestClient) -> None:
    [cash] = client.get("/v1/changes").json()["accounts"]
    marco = str(uuid7())
    split = {
        "id": str(uuid7()),
        "amount": "-100.00",
        "kind": "expense",
        "classified_by": "user",
        "advance": {
            "mode": "my_part",
            "my_part": "25.00",
            "debtors": [{"person_id": marco, "expected_share": "50.00"}],
        },
    }

    pushed = client.post(
        "/v1/changes",
        json={
            "mutations": [
                {"type": "upsert_person", "id": str(uuid7()), "person_id": marco, "name": "Marco"},
                {
                    "type": "upsert_manual_movement",
                    "id": str(uuid7()),
                    "movement_id": str(uuid7()),
                    "account_id": cash["id"],
                    "date": "2026-11-20",
                    "amount": "-100.00",
                    "description": "Cena",
                    "base_splits_version": 0,
                    "splits": [split],
                },
            ]
        },
    ).json()

    assert [r["outcome"] for r in pushed["results"]] == ["applied", "applied"]
    [movement] = client.get("/v1/changes").json()["movements"]
    [synced] = movement["splits"]
    assert synced["advance"] == {
        "mode": "my_part",
        "parts": None,
        "my_part": "25.00",
        "closed_on": None,
        "debtors": [{"person_id": marco, "expected_share": "50.00"}],
    }
    assert synced["person_id"] is None


def test_a_refund_goes_up_with_the_expense_it_pays_back(client: TestClient) -> None:
    [cash] = client.get("/v1/changes").json()["accounts"]
    expense_id = str(uuid7())

    def typed(amount: str, split: dict[str, object]) -> dict[str, object]:
        return {
            "type": "upsert_manual_movement",
            "id": str(uuid7()),
            "movement_id": str(uuid7()),
            "account_id": cash["id"],
            "date": "2026-11-20",
            "amount": amount,
            "description": "Cena",
            "base_splits_version": 0,
            "splits": [{"amount": amount, "classified_by": "user", **split}],
        }

    pushed = client.post(
        "/v1/changes",
        json={
            "mutations": [
                typed("-100.00", {"id": expense_id, "kind": "expense"}),
                typed(
                    "75.00",
                    {
                        "id": str(uuid7()),
                        "kind": "refund",
                        "allocations": [{"expense_split_id": expense_id, "amount": "75.00"}],
                    },
                ),
            ]
        },
    ).json()

    assert [r["outcome"] for r in pushed["results"]] == ["applied", "applied"]
    movements = client.get("/v1/changes").json()["movements"]
    [refund] = [m["splits"][0] for m in movements if m["amount"] == "75.00"]
    assert refund["allocations"] == [{"expense_split_id": expense_id, "amount": "75.00"}]
    [expense] = [m["splits"][0] for m in movements if m["amount"] == "-100.00"]
    assert expense["allocations"] == []


def test_a_person_goes_up_and_comes_back(client: TestClient) -> None:
    person_id = str(uuid7())

    pushed = client.post(
        "/v1/changes",
        json={
            "mutations": [
                {
                    "type": "upsert_person",
                    "id": str(uuid7()),
                    "person_id": person_id,
                    "name": "Marco",
                }
            ]
        },
    ).json()

    assert [r["outcome"] for r in pushed["results"]] == ["applied"]
    [person] = client.get("/v1/changes").json()["people"]
    assert (person["id"], person["name"], person["deleted_at"]) == (person_id, "Marco", None)


def test_a_tracking_start_goes_up_and_comes_back(client: TestClient) -> None:
    assert client.get("/v1/changes").json()["preferences"] is None
    mutation = {"type": "set_tracking_start", "id": str(uuid7()), "tracking_start": "2026-12-01"}

    pushed = client.post("/v1/changes", json={"mutations": [mutation]}).json()

    assert [r["outcome"] for r in pushed["results"]] == ["applied"]
    assert client.get("/v1/changes").json()["preferences"]["tracking_start"] == "2026-12-01"


def test_a_left_out_tracking_start_means_all_of_them(client: TestClient) -> None:
    mutations = [
        {"type": "set_tracking_start", "id": str(uuid7()), "tracking_start": "2026-12-01"},
        {"type": "set_tracking_start", "id": str(uuid7())},
    ]

    client.post("/v1/changes", json={"mutations": mutations})

    assert client.get("/v1/changes").json()["preferences"]["tracking_start"] is None


def test_home_cards_go_up_and_come_back_in_order(client: TestClient) -> None:
    cards = ["pace", "spent", "month_trend:12"]
    mutation = {"type": "set_home_cards", "id": str(uuid7()), "home_cards": cards}

    pushed = client.post("/v1/changes", json={"mutations": [mutation]}).json()

    assert [r["outcome"] for r in pushed["results"]] == ["applied"]
    assert client.get("/v1/changes").json()["preferences"]["home_cards"] == cards


@pytest.mark.parametrize("cards", [["x"] * 31, ["x" * 81], [""]])
def test_home_cards_have_limits(client: TestClient, cards: list[str]) -> None:
    mutation = {"type": "set_home_cards", "id": str(uuid7()), "home_cards": cards}

    assert client.post("/v1/changes", json={"mutations": [mutation]}).status_code == 422


def test_an_event_goes_up_and_comes_back_on_its_expense(client: TestClient) -> None:
    [cash] = client.get("/v1/changes").json()["accounts"]
    event_id = str(uuid7())

    pushed = client.post(
        "/v1/changes",
        json={
            "mutations": [
                {
                    "type": "upsert_event",
                    "id": str(uuid7()),
                    "event_id": event_id,
                    "name": "Amsterdam",
                    "start_date": "2026-05-01",
                    "archived": False,
                },
                {
                    "type": "upsert_manual_movement",
                    "id": str(uuid7()),
                    "movement_id": str(uuid7()),
                    "account_id": cash["id"],
                    "date": "2026-05-02",
                    "amount": "-40.00",
                    "description": "Cena",
                    "base_splits_version": 0,
                    "splits": [
                        {
                            "id": str(uuid7()),
                            "amount": "-40.00",
                            "kind": "expense",
                            "classified_by": "user",
                            "event_id": event_id,
                        }
                    ],
                },
            ]
        },
    ).json()

    assert [r["outcome"] for r in pushed["results"]] == ["applied", "applied"]
    changes = client.get("/v1/changes").json()
    [event] = changes["events"]
    assert event == {
        "id": event_id,
        "name": "Amsterdam",
        "start_date": "2026-05-01",
        "end_date": None,
        "archived_at": None,
        "version": event["version"],
        "deleted_at": None,
    }
    [movement] = changes["movements"]
    assert movement["splits"][0]["event_id"] == event_id


def test_an_accrual_goes_up_and_comes_back_on_its_expense(client: TestClient) -> None:
    [cash] = client.get("/v1/changes").json()["accounts"]
    car_tax = {"start": "2026-03-01", "months": 12}

    pushed = client.post(
        "/v1/changes",
        json={
            "mutations": [
                {
                    "type": "upsert_manual_movement",
                    "id": str(uuid7()),
                    "movement_id": str(uuid7()),
                    "account_id": cash["id"],
                    "date": "2026-03-15",
                    "amount": "-145.37",
                    "description": "Bollo auto",
                    "base_splits_version": 0,
                    "splits": [
                        {
                            "id": str(uuid7()),
                            "amount": "-145.37",
                            "kind": "expense",
                            "classified_by": "user",
                            "accrual": car_tax,
                        }
                    ],
                },
            ]
        },
    ).json()

    assert [r["outcome"] for r in pushed["results"]] == ["applied"]
    [movement] = client.get("/v1/changes").json()["movements"]
    assert movement["splits"][0]["accrual"] == car_tax
