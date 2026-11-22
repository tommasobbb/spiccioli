"""An advance travels inside its expense split, through the same replace_splits."""

import datetime as dt
from decimal import Decimal
from uuid import uuid7

from sqlalchemy.orm import Session

from spiccioli.db.models import User
from spiccioli.domain.advances import Advance, AdvanceMode
from spiccioli.domain.movement import ClassifiedBy, SplitKind
from spiccioli.services.changes import pull_changes, splits_versions
from spiccioli.services.mutations import Outcome, Rejection, ReplaceSplits, SplitDraft
from tests.db.factories import seed
from tests.services.test_push import live_splits, push

DIVIDED_BY_4 = Advance(AdvanceMode.EQUAL_SPLIT, parts=4)


def dinner(
    advance: Advance | None, kind: SplitKind | None = SplitKind.EXPENSE, split_id: object = None
) -> SplitDraft:
    return SplitDraft(
        split_id or uuid7(),  # type: ignore[arg-type]
        Decimal("-1.20"),
        kind,
        ClassifiedBy.USER,
        advance=advance,
    )


def test_an_advance_is_saved_on_its_expense(db: Session, user: User) -> None:
    movement = seed(db, user)

    [result] = push(db, user, ReplaceSplits(uuid7(), movement.id, 1, (dinner(DIVIDED_BY_4),)))

    assert result.outcome is Outcome.APPLIED
    [split] = live_splits(db, movement)
    assert (split.advance_mode, split.advance_parts) == (AdvanceMode.EQUAL_SPLIT, 4)
    assert split.advance_my_part is None


def test_closing_an_advance_by_hand_is_saved(db: Session, user: User) -> None:
    movement = seed(db, user)
    split_id = uuid7()
    [first] = push(
        db, user, ReplaceSplits(uuid7(), movement.id, 1, (dinner(DIVIDED_BY_4, split_id=split_id),))
    )
    closed = Advance(AdvanceMode.EQUAL_SPLIT, parts=4, closed_on=dt.date(2026, 11, 30))

    [second] = push(
        db,
        user,
        ReplaceSplits(
            uuid7(), movement.id, first.splits_version or 0, (dinner(closed, split_id=split_id),)
        ),
    )

    assert second.outcome is Outcome.APPLIED
    [split] = live_splits(db, movement)
    assert split.advance_closed_on == dt.date(2026, 11, 30)


def test_the_same_advance_twice_is_applied_once(db: Session, user: User) -> None:
    movement = seed(db, user)
    mutation = ReplaceSplits(
        uuid7(), movement.id, 1, (dinner(Advance(AdvanceMode.MY_PART, my_part=Decimal("0.30"))),)
    )
    [first] = push(db, user, mutation)

    [again] = push(db, user, mutation)

    assert again.outcome is Outcome.APPLIED
    assert again.splits_version == first.splits_version


def test_leaving_the_advance_out_removes_it(db: Session, user: User) -> None:
    movement = seed(db, user)
    split_id = uuid7()
    [first] = push(
        db, user, ReplaceSplits(uuid7(), movement.id, 1, (dinner(DIVIDED_BY_4, split_id=split_id),))
    )

    push(
        db,
        user,
        ReplaceSplits(
            uuid7(), movement.id, first.splits_version or 0, (dinner(None, split_id=split_id),)
        ),
    )

    [split] = live_splits(db, movement)
    assert split.advance_mode is None
    assert split.advance_parts is None


def test_an_advance_on_an_income_is_rejected(db: Session, user: User) -> None:
    movement = seed(db, user)

    [result] = push(
        db,
        user,
        ReplaceSplits(uuid7(), movement.id, 1, (dinner(DIVIDED_BY_4, kind=SplitKind.INCOME),)),
    )

    assert (result.outcome, result.rejection) == (
        Outcome.REJECTED,
        Rejection.ADVANCE_NOT_ON_EXPENSE,
    )


def test_an_advance_that_makes_no_sense_is_rejected(db: Session, user: User) -> None:
    movement = seed(db, user)
    before = splits_versions(db, [movement.id])

    [result] = push(
        db,
        user,
        ReplaceSplits(
            uuid7(), movement.id, 1, (dinner(Advance(AdvanceMode.EQUAL_SPLIT, parts=1)),)
        ),
    )

    assert (result.outcome, result.rejection) == (Outcome.REJECTED, Rejection.BAD_ADVANCE)
    assert splits_versions(db, [movement.id]) == before


def test_the_advance_reaches_the_other_device(db: Session, user: User) -> None:
    movement = seed(db, user)
    push(db, user, ReplaceSplits(uuid7(), movement.id, 1, (dinner(DIVIDED_BY_4),)))

    changes = pull_changes(db, user, since=0, limit=100)

    [split] = changes.splits[movement.id]
    assert (split.advance_mode, split.advance_parts) == (AdvanceMode.EQUAL_SPLIT, 4)
