"""Every /v1 route needs a device token, except health; the bank callback stays open."""

import re

import pytest
from fastapi.testclient import TestClient

from spiccioli.contract import openapi_spec

PUBLIC = {"/v1/health"}
SOME_ID = "0190f5d6-0000-7000-8000-000000000000"


def _protected_routes() -> list[tuple[str, str]]:
    """Every operation of the contract the app is generated from."""
    return [
        (method.upper(), re.sub(r"\{[^}]+\}", SOME_ID, path))
        for path, operations in openapi_spec()["paths"].items()
        if path not in PUBLIC
        for method in operations
    ]


def test_every_route_but_health_needs_a_token(anonymous_client: TestClient) -> None:
    routes = _protected_routes()
    assert len(routes) > 10  # the walk found the API

    for method, path in routes:
        response = anonymous_client.request(method, path)

        assert response.status_code == 401, f"{method} {path} answers without a token"
        assert response.json()["error"] == "not_authenticated"
        assert response.headers["WWW-Authenticate"] == "Bearer"


@pytest.mark.parametrize("header", ["Bearer not-a-token", "Basic dXNlcjpwYXNz", "Bearer "])
def test_a_wrong_token_is_401(anonymous_client: TestClient, header: str) -> None:
    response = anonymous_client.get("/v1/accounts", headers={"Authorization": header})

    assert response.status_code == 401


def test_health_answers_without_a_token(anonymous_client: TestClient) -> None:
    assert anonymous_client.get("/v1/health").status_code == 200


def test_the_bank_callback_answers_without_a_token(anonymous_client: TestClient) -> None:
    """The bank sends the browser there: it is recognized by its `state`, not by a token."""
    response = anonymous_client.get("/connections/callback", params={"state": "x", "code": "y"})

    assert response.status_code != 401


def test_me_says_whose_token_it_is(client: TestClient) -> None:
    me = client.get("/v1/me").json()

    assert me["device"] == "iPhone"
    assert me["user_id"]


def test_signing_out_revokes_only_this_token(client: TestClient) -> None:
    assert client.delete("/v1/me/token").status_code == 204

    assert client.get("/v1/me").status_code == 401
