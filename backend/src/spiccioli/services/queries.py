"""Read-only queries for the API: accounts with their latest balances."""

from dataclasses import dataclass
from uuid import UUID

from sqlalchemy import select
from sqlalchemy.orm import Session

from spiccioli.db.models import Account, BalanceSnapshot, User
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
