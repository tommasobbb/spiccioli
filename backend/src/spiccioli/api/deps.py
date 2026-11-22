"""FastAPI dependencies shared by the routers (dependency injection via `Depends`).

Tests replace any of these with `app.dependency_overrides`.
"""

import datetime as dt
from collections.abc import Iterator
from typing import Annotated

from fastapi import Depends, Request
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy.orm import Session

from spiccioli.config import Settings
from spiccioli.crypto import Cipher
from spiccioli.db.models import DeviceToken, User
from spiccioli.providers.base import BankProvider
from spiccioli.services.auth import authenticate
from spiccioli.services.errors import NotAuthenticatedError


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


# auto_error=False: a missing token becomes our own 401 ("not_authenticated"), like a wrong one.
_bearer = HTTPBearer(auto_error=False, description="A device token from `make token`.")


def get_current_token(
    session: SessionDep,
    credentials: Annotated[HTTPAuthorizationCredentials | None, Depends(_bearer)],
) -> DeviceToken:
    """The token in `Authorization: Bearer ...`. Every /v1 route but health needs one."""
    if credentials is None:
        raise NotAuthenticatedError("missing token")
    return authenticate(session, credentials.credentials)


TokenDep = Annotated[DeviceToken, Depends(get_current_token)]


def get_current_user(token: TokenDep) -> User:
    return token.user


UserDep = Annotated[User, Depends(get_current_user)]
