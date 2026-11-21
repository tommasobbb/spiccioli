"""Read-only queries for the API: accounts with balances, movements page by page."""

import datetime as dt
from dataclasses import dataclass
from uuid import UUID

from sqlalchemy import and_, or_, select
from sqlalchemy.orm import Session

from spiccioli.db.models import Account, BalanceSnapshot, Movement, User
from spiccioli.domain.account import BalanceType


@dataclass(frozen=True, slots=True)
class AccountWithBalances:
    account: Account
    balances: list[BalanceSnapshot]  # latest per balance type


def list_accounts(session: Session, user: User) -> list[AccountWithBalances]:
    accounts = session.scalars(
        select(Account)
        .where(Account.user_id == user.id, Account.deleted_at.is_(None))
        .order_by(Account.created_at)
    )
    return [AccountWithBalances(a, _latest_balances(session, a.id)) for a in accounts]


def _latest_balances(session: Session, account_id: UUID) -> list[BalanceSnapshot]:
    latest = []
    for balance_type in BalanceType:
        snapshot = session.scalars(
            select(BalanceSnapshot)
            .where(
                BalanceSnapshot.account_id == account_id,
                BalanceSnapshot.balance_type == balance_type,
            )
            .order_by(BalanceSnapshot.observed_at.desc())
            .limit(1)
        ).first()
        if snapshot is not None:
            latest.append(snapshot)
    return latest


@dataclass(frozen=True, slots=True)
class MovementCursor:
    """Keyset pagination on (date, id), newest first: stable while rows are added."""

    date: dt.date
    id: UUID

    def encode(self) -> str:
        return f"{self.date.isoformat()}_{self.id}"

    @classmethod
    def decode(cls, value: str) -> MovementCursor:
        day, _, movement_id = value.partition("_")
        return cls(dt.date.fromisoformat(day), UUID(movement_id))


def list_movements(
    session: Session,
    user: User,
    *,
    account_id: UUID | None,
    cursor: MovementCursor | None,
    limit: int,
) -> tuple[list[Movement], MovementCursor | None]:
    query = select(Movement).where(Movement.user_id == user.id, Movement.deleted_at.is_(None))
    if account_id is not None:
        query = query.where(Movement.account_id == account_id)
    if cursor is not None:
        query = query.where(
            or_(
                Movement.date < cursor.date,
                and_(Movement.date == cursor.date, Movement.id < cursor.id),
            )
        )
    rows = list(
        session.scalars(query.order_by(Movement.date.desc(), Movement.id.desc()).limit(limit + 1))
    )
    page = rows[:limit]
    next_cursor = MovementCursor(page[-1].date, page[-1].id) if len(rows) > limit else None
    return page, next_cursor
