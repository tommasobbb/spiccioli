"""FastAPI dependencies shared by the routers (dependency injection via `Depends`).

Tests replace any of these with `app.dependency_overrides`.
"""

import datetime as dt
from collections.abc import Iterator
from typing import Annotated

from fastapi import Depends, Request
from sqlalchemy.orm import Session

from spiccioli.config import Settings
from spiccioli.crypto import Cipher
from spiccioli.db.models import User
from spiccioli.providers.base import BankProvider
from spiccioli.services.users import get_or_create_dev_user


def get_session(request: Request) -> Iterator[Session]:
    """One transaction per request: committed if the endpoint succeeds, rolled back if not."""
    with request.app.state.session_factory.begin() as session:
        yield session


def get_settings(request: Request) -> Settings:
    settings: Settings = request.app.state.settings
    return settings


def get_provider(request: Request) -> BankProvider:
    provider: BankProvider = request.app.state.provider
    return provider


def get_cipher(request: Request) -> Cipher:
    cipher: Cipher = request.app.state.cipher
    return cipher


def get_now() -> dt.datetime:
    return dt.datetime.now(dt.UTC)


SessionDep = Annotated[Session, Depends(get_session)]
SettingsDep = Annotated[Settings, Depends(get_settings)]
ProviderDep = Annotated[BankProvider, Depends(get_provider)]
CipherDep = Annotated[Cipher, Depends(get_cipher)]
NowDep = Annotated[dt.datetime, Depends(get_now)]


def get_current_user(session: SessionDep) -> User:
    """The single development user. The only thing to replace with Sign in with Apple."""
    return get_or_create_dev_user(session)


UserDep = Annotated[User, Depends(get_current_user)]
