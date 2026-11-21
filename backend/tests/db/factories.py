"""Synced rows without a bank: a cash account and a coffee paid in cash."""

import datetime as dt
from decimal import Decimal

from sqlalchemy.orm import Session

from spiccioli.db.models import Account, Movement, Split, User
from spiccioli.domain.account import AccountType, Feed
from spiccioli.domain.movement import ClassifiedBy, MovementStatus, Origin, Review


def cash_account(user: User) -> Account:
    return Account(
        user_id=user.id, name="Contanti", type=AccountType.CASH, feed=Feed.MANUAL, currency="EUR"
    )


def coffee(user: User, account: Account) -> Movement:
    movement = Movement(
        user_id=user.id,
        account_id=account.id,
        date=dt.date(2026, 11, 20),
        amount=Decimal("-1.20"),
        currency="EUR",
        base_amount=Decimal("-1.20"),
        description="Caffe",
        status=MovementStatus.BOOKED,
        origin=Origin.MANUAL,
        review=Review.NEW,
    )
    movement.splits.append(
        Split(
            user_id=user.id,
            amount=Decimal("-1.20"),
            currency="EUR",
            kind=None,
            classified_by=ClassifiedBy.AUTO,
        )
    )
    return movement


def seed(db: Session, user: User) -> Movement:
    account = cash_account(user)
    db.add(account)
    db.flush()
    movement = coffee(user, account)
    db.add(movement)
    db.flush()
    return movement
