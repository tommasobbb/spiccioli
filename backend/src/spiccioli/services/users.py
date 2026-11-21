"""Users. Until Sign in with Apple exists there is a single development user."""

from sqlalchemy import select
from sqlalchemy.orm import Session

from spiccioli.db.models import User
from spiccioli.services.accounts import seed_default_accounts
from spiccioli.services.categories import seed_default_categories


def get_or_create_dev_user(session: Session) -> User:
    user = session.scalars(select(User).order_by(User.created_at).limit(1)).first()
    if user is None:
        user = User(base_currency="EUR")
        session.add(user)
        session.flush()
    # Idempotent: also gives the default set to a development user born before categories or
    # the cash account. With Sign in with Apple this moves to sign-up.
    seed_default_categories(session, user)
    seed_default_accounts(session, user)
    return user
