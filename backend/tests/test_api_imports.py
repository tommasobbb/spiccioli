"""Importing a Satispay export through HTTP; its movements reach devices through /v1/changes."""

from fastapi.testclient import TestClient

from tests.importers.satispay_files import FIXTURE

XLSX = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"


def upload(client: TestClient, content: bytes) -> tuple[int, dict[str, object]]:
    response = client.post("/v1/imports/satispay", files={"file": ("export.xlsx", content, XLSX)})
    return response.status_code, response.json()


def test_import_answers_with_counts_and_devices_pull_the_movements(client: TestClient) -> None:
    status, body = upload(client, FIXTURE.read_bytes())

    assert status == 200
    assert body == {"new": 11, "updated": 0, "removed": 0, "skipped": 0}
    changes = client.get("/v1/changes", params={"since": 0}).json()
    keys = {a["key"] for a in changes["accounts"]}
    assert {"satispay", "satispay_meal_vouchers"} <= keys
    assert {"-1.10", "-40.00"} <= {m["amount"] for m in changes["movements"]}


def test_importing_the_same_file_twice_is_harmless(client: TestClient) -> None:
    upload(client, FIXTURE.read_bytes())

    status, body = upload(client, FIXTURE.read_bytes())

    assert status == 200
    assert body["new"] == 0


def test_a_file_that_is_not_a_satispay_export_is_refused(client: TestClient) -> None:
    status, body = upload(client, b"Data,Nome,Importo\n")

    assert status == 415  # not 422: that one is FastAPI's own, for a malformed request
    assert body["error"] == "unsupported_file"


def test_a_file_over_the_limit_is_refused(client: TestClient) -> None:
    status, body = upload(client, b"x" * (5 * 1024 * 1024 + 1))

    assert status == 413
    assert body["error"] == "file_too_large"
