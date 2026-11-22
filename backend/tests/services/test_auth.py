"""Device tokens: made for the owner, stored only as a hash, revoked one device at a time."""

import hashlib

import pytest
from sqlalchemy import select
from sqlalchemy.orm import Session

from spiccioli.db.models import DeviceToken, User
from spiccioli.services.auth import authenticate, issue_token, list_tokens, revoke_token
from spiccioli.services.errors import NotAuthenticatedError, NotFoundError


def test_a_token_lets_its_device_in(db: Session, user: User) -> None:
    issued, plain = issue_token(db, user, "iPhone")

    token = authenticate(db, plain)

    assert token.id == issued.id
    assert token.user.id == user.id
    assert token.device == "iPhone"


def test_only_the_hash_of_a_token_is_stored(db: Session, user: User) -> None:
    _, plain = issue_token(db, user, "iPhone")

    [stored] = db.scalars(select(DeviceToken)).all()

    assert stored.token_hash == hashlib.sha256(plain.encode()).hexdigest()
    assert plain not in stored.token_hash


def test_every_token_is_different(db: Session, user: User) -> None:
    _, first = issue_token(db, user, "iPhone")
    _, second = issue_token(db, user, "iPhone")

    assert first != second
    assert len(first) >= 43  # 32 random bytes, base64


@pytest.mark.parametrize("plain", ["", "nope", "Bearer x"])
def test_an_unknown_token_is_refused(db: Session, user: User, plain: str) -> None:
    issue_token(db, user, "iPhone")

    with pytest.raises(NotAuthenticatedError):
        authenticate(db, plain)


def test_revoking_one_device_leaves_the_others_in(db: Session, user: User) -> None:
    iphone, iphone_plain = issue_token(db, user, "iPhone")
    _, mac_plain = issue_token(db, user, "Mac")

    revoke_token(db, iphone.id)

    with pytest.raises(NotAuthenticatedError):
        authenticate(db, iphone_plain)
    assert authenticate(db, mac_plain).device == "Mac"
    assert [token.device for token in list_tokens(db)] == ["Mac"]


def test_revoking_an_unknown_token_says_so(db: Session, user: User) -> None:
    token, _ = issue_token(db, user, "iPhone")
    revoke_token(db, token.id)

    with pytest.raises(NotFoundError):
        revoke_token(db, token.id)
