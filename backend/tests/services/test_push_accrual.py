"""Pushing an accrual: kept on the split as said, checked for its shape and its kind."""

import datetime as dt
from uuid import uuid7

import pytest
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from spiccioli.db.models import Movement, User
from spiccioli.domain.accrual import Accrual
from spiccioli.domain.movement import ClassifiedBy, SplitKind
from spiccioli.services.mutations import (
    Outcome,
    Rejection,
    ReplaceSplits,
    SplitDraft,
)
from tests.db.factories import seed
from tests.services.test_push import live_splits, push

CAR_TAX = Accrual(dt.date(2026, 3, 1), 12)


def accrued(
    movement: Movement, accrual: Accrual | None, kind: SplitKind = SplitKind.EXPENSE
) -> ReplaceSplits:
    split = movement.splits[0]
    draft = SplitDraft(split.id, split.amount, kind, ClassifiedBy.USER, accrual=accrual)
    return ReplaceSplits(uuid7(), movement.id, movement.version, (draft,))


def test_an_accrual_is_kept_on_the_split(db: Session, user: User) -> None:
    movement = seed(db, user)

    [result] = push(db, user, accrued(movement, CAR_TAX))

    assert result.outcome is Outcome.APPLIED
    [split] = live_splits(db, movement)
    assert (split.accrual_start, split.accrual_months) == (dt.date(2026, 3, 1), 12)


def test_the_same_accrual_sent_twice_changes_nothing(db: Session, user: User) -> None:
    movement = seed(db, user)
    push(db, user, accrued(movement, CAR_TAX))
    version = live_splits(db, movement)[0].version

    [result] = push(db, user, accrued(movement, CAR_TAX))

    assert result.outcome is Outcome.APPLIED
    assert live_splits(db, movement)[0].version == version


def test_leaving_the_accrual_out_takes_it_away(db: Session, user: User) -> None:
    movement = seed(db, user)
    push(db, user, accrued(movement, CAR_TAX))

    [result] = push(db, user, accrued(movement, None))

    assert result.outcome is Outcome.APPLIED
    [split] = live_splits(db, movement)
    assert (split.accrual_start, split.accrual_months) == (None, None)


def test_a_transfer_cannot_count_on_several_months(db: Session, user: User) -> None:
    movement = seed(db, user)

    [result] = push(db, user, accrued(movement, CAR_TAX, SplitKind.TRANSFER))

    assert result.rejection is Rejection.ACCRUAL_NOT_ON_THIS_KIND


def test_an_accrual_of_25_months_is_rejected(db: Session, user: User) -> None:
    movement = seed(db, user)

    [result] = push(db, user, accrued(movement, Accrual(dt.date(2026, 3, 1), 25)))

    assert result.rejection is Rejection.BAD_ACCRUAL


def test_the_database_keeps_an_accrual_off_a_transfer(db: Session, user: User) -> None:
    movement = seed(db, user)
    [split] = live_splits(db, movement)
    split.kind = SplitKind.TRANSFER
    split.accrual_start = dt.date(2026, 3, 1)
    split.accrual_months = 12

    with pytest.raises(IntegrityError, match="accrual_on_expense_income_or_refund"):
        db.flush()
