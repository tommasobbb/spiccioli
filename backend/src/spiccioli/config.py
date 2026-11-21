"""Application settings, read from environment variables and the repo-root `.env` file."""

from functools import lru_cache
from pathlib import Path

from pydantic_settings import BaseSettings, SettingsConfigDict

_REPO_ROOT = Path(__file__).resolve().parents[3]


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=_REPO_ROOT / ".env", extra="ignore")

    database_url: str = "postgresql+psycopg://spiccioli:spiccioli@localhost:5432/spiccioli"


@lru_cache
def get_settings() -> Settings:
    return Settings()
