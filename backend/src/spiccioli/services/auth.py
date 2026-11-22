"""Device tokens: how a device proves it may read the owner's data.

A token is 32 random bytes, made from the command line (`spiccioli token create iPhone`) and
pasted once into the app. The database keeps only its SHA-256, so a copy of the database does not
let anyone in; looking a token up by its hash also makes the comparison timing-safe.
"""

import hashlib
import secrets
from uuid import UUID

from sqlalchemy import select
from sqlalchemy.orm import Session

from spiccioli.db.models import DeviceToken, User
from spiccioli.services.errors import NotAuthenticatedError, NotFoundError

TOKEN_BYTES = 32


def issue_token(session: Session, user: User, device: str) -> tuple[DeviceToken, str]:
    """A new token for `device`. The plain token is returned only here: show it, never store it."""
    plain = secrets.token_urlsafe(TOKEN_BYTES)
    token = DeviceToken(user_id=user.id, device=device, token_hash=_hash(plain))
    session.add(token)
    session.flush()
    return token, plain


def authenticate(session: Session, plain: str) -> DeviceToken:
    token = session.scalars(
        select(DeviceToken).where(DeviceToken.token_hash == _hash(plain))
    ).first()
    if token is None:
        raise NotAuthenticatedError("unknown or revoked token")
    return token


def list_tokens(session: Session) -> list[DeviceToken]:
    return list(session.scalars(select(DeviceToken).order_by(DeviceToken.created_at)))


def revoke_token(session: Session, token_id: UUID) -> None:
    token = session.get(DeviceToken, token_id)
    if token is None:
        raise NotFoundError("no such token")
    session.delete(token)
    session.flush()


def _hash(plain: str) -> str:
    return hashlib.sha256(plain.encode()).hexdigest()
