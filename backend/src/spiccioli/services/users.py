"""Users. Until Sign in with Apple exists there is a single development user."""

from sqlalchemy import select
from sqlalchemy.orm import Session

from spiccioli.db.models import User


def get_or_create_dev_user(session: Session) -> User:
    user = session.scalars(select(User).order_by(User.created_at).limit(1)).first()
    if user is None:
        user = User(base_currency="EUR")
        session.add(user)
        session.flush()
    return user
