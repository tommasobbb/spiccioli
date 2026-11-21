"""Application settings, read from environment variables and the repo-root `.env` file."""

from functools import lru_cache
from pathlib import Path
from typing import Literal

from pydantic import SecretStr
from pydantic_settings import BaseSettings, SettingsConfigDict

_REPO_ROOT = Path(__file__).resolve().parents[3]


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file=_REPO_ROOT / ".env", extra="ignore", env_ignore_empty=True
    )

    database_url: str = "postgresql+psycopg://spiccioli:spiccioli@localhost:5432/spiccioli"

    # Fernet key that encrypts bank session ids at rest (see .env.example to generate one).
    encryption_key: SecretStr | None = None

    # Bank provider: "fake" works offline with sample data, "enable_banking" talks to the bank.
    bank_provider: Literal["fake", "enable_banking"] = "fake"
    enable_banking_application_id: str | None = None
    enable_banking_private_key_path: Path | None = None
    enable_banking_private_key_pem: SecretStr | None = None  # wins over the path (for hosting)
    enable_banking_base_url: str = "https://api.enablebanking.com"
    enable_banking_redirect_url: str = "https://localhost:8000/connections/callback"

    # On the first sync of a new connection, import only the last N days.
    initial_history_days: int = 7


@lru_cache
def get_settings() -> Settings:
    return Settings()
