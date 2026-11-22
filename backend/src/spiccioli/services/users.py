"""Users. Spiccioli has one user for now, the owner: devices get in with a token made for them
(services/auth.py), not with a sign-up."""

from sqlalchemy import select
from sqlalchemy.orm import Session

from spiccioli.db.models import User
from spiccioli.services.accounts import seed_default_accounts
from spiccioli.services.categories import seed_default_categories


def get_or_create_owner(session: Session) -> User:
    """The oldest user, made with the default set on first use."""
    user = session.scalars(select(User).order_by(User.created_at).limit(1)).first()
    if user is None:
        user = User(base_currency="EUR")
        session.add(user)
        session.flush()
    # Idempotent: also gives the default set to a user born before categories or the cash account.
    seed_default_categories(session, user)
    seed_default_accounts(session, user)
    return user
