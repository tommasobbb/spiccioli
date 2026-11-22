"""Shared fixtures.

Tests run against a real Postgres (started with `make db`), in a separate database
`spiccioli_test` that is created and migrated once per test session, and emptied
after every test that touches it.
"""

import datetime as dt
import os
from collections.abc import Iterator
from pathlib import Path

import pytest
from alembic import command
from alembic.config import Config
from cryptography.fernet import Fernet
from fastapi.testclient import TestClient
from pydantic import SecretStr
from sqlalchemy import Engine, create_engine, make_url, text
from sqlalchemy.orm import Session

from spiccioli.app import create_app
from spiccioli.config import Settings
from spiccioli.crypto import Cipher
from spiccioli.db.base import Base
from spiccioli.db.models import User
from spiccioli.providers.fake import FakeProvider
from spiccioli.services.auth import issue_token
from spiccioli.services.users import get_or_create_owner

BACKEND_DIR = Path(__file__).resolve().parents[1]
DEFAULT_TEST_DATABASE_URL = "postgresql+psycopg://spiccioli:spiccioli@localhost:5432/spiccioli_test"
NOW = dt.datetime(2026, 11, 21, 12, 0, tzinfo=dt.UTC)


def _ensure_database_exists(url: str) -> None:
    target = make_url(url)
    admin = create_engine(target.set(database="postgres"), isolation_level="AUTOCOMMIT")
    with admin.connect() as connection:
        exists = connection.execute(
            text("SELECT 1 FROM pg_database WHERE datname = :name"), {"name": target.database}
        ).scalar()
        if not exists:
            connection.execute(text(f'CREATE DATABASE "{target.database}"'))
    admin.dispose()


def _migrate(url: str) -> None:
    config = Config(BACKEND_DIR / "alembic.ini")
    config.set_main_option("sqlalchemy.url", url)
    config.attributes["configure_logger"] = False
    command.upgrade(config, "head")


def _truncate_all(engine: Engine) -> None:
    tables = ", ".join(f'"{table.name}"' for table in Base.metadata.sorted_tables)
    with engine.begin() as connection:
        connection.execute(text(f"TRUNCATE {tables} CASCADE"))


@pytest.fixture(scope="session")
def test_settings() -> Settings:
    url = os.environ.get("TEST_DATABASE_URL", DEFAULT_TEST_DATABASE_URL)
    _ensure_database_exists(url)
    _migrate(url)
    return Settings(
        database_url=url,
        encryption_key=SecretStr(Fernet.generate_key().decode()),
        bank_provider="fake",
        initial_history_days=7,
    )


@pytest.fixture(scope="session")
def engine(test_settings: Settings) -> Iterator[Engine]:
    engine = create_engine(test_settings.database_url)
    yield engine
    engine.dispose()


@pytest.fixture
def db(engine: Engine) -> Iterator[Session]:
    """A session on the test database; everything is wiped afterwards."""
    with Session(engine, expire_on_commit=False) as session:
        yield session
        session.rollback()
    _truncate_all(engine)


@pytest.fixture
def user(db: Session) -> User:
    user = User(base_currency="EUR")
    db.add(user)
    db.flush()
    return user


@pytest.fixture
def cipher(test_settings: Settings) -> Cipher:
    assert test_settings.encryption_key is not None
    return Cipher(test_settings.encryption_key.get_secret_value())


@pytest.fixture
def provider() -> FakeProvider:
    return FakeProvider(now=lambda: NOW)


@pytest.fixture
def client(anonymous_client: TestClient, device_token: str) -> TestClient:
    """The API as the owner's iPhone sees it: every request carries its token."""
    anonymous_client.headers["Authorization"] = f"Bearer {device_token}"
    return anonymous_client


@pytest.fixture
def anonymous_client(
    test_settings: Settings, engine: Engine, provider: FakeProvider
) -> Iterator[TestClient]:
    """The API with no token: only health and the bank callback answer."""
    with TestClient(create_app(test_settings, provider=provider)) as test_client:
        yield test_client
    _truncate_all(engine)


@pytest.fixture
def device_token(engine: Engine) -> str:
    """A token for the owner, committed (the app under test opens its own sessions)."""
    with Session(engine) as session, session.begin():
        _, plain = issue_token(session, get_or_create_owner(session), "iPhone")
    return plain
