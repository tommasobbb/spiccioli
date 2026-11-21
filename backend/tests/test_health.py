from fastapi.testclient import TestClient

from spiccioli.app import create_app
from spiccioli.config import Settings


def test_health_reports_ok_when_database_is_reachable(client: TestClient) -> None:
    response = client.get("/v1/health")

    assert response.status_code == 200
    assert response.json() == {"status": "ok", "db": "ok"}


def test_health_reports_unavailable_when_database_is_down() -> None:
    # Nothing listens on port 1: the connection fails immediately.
    settings = Settings(
        database_url="postgresql+psycopg://nobody:nothing@localhost:1/none", bank_provider="fake"
    )

    with TestClient(create_app(settings)) as client:
        response = client.get("/v1/health")

    assert response.status_code == 503
    assert response.json() == {"status": "degraded", "db": "unavailable"}
