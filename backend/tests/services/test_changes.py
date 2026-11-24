"""Pulling changes by version: nothing missed, nothing split, deleted rows included."""

import datetime as dt
from decimal import Decimal

from sqlalchemy import Engine
from sqlalchemy.orm import Session

from spiccioli.db.models import Event, Split, User
from spiccioli.domain.movement import ClassifiedBy, SplitKind
from spiccioli.services.changes import pull_changes
from tests.conftest import NOW
from tests.db.factories import cash_account, coffee, seed


def test_from_zero_returns_everything_with_splits(db: Session, user: User) -> None:
    movement = seed(db, user)

    changes = pull_changes(db, user, since=0, limit=500)

    assert (changes.until, changes.has_more) == (1, False)
    assert [a.id for a in changes.accounts] == [movement.account_id]
    assert [m.id for m in changes.movements] == [movement.id]
    assert [s.id for s in changes.splits[movement.id]] == [movement.splits[0].id]


def test_nothing_new_returns_nothing(db: Session, user: User) -> None:
    seed(db, user)

    changes = pull_changes(db, user, since=1, limit=500)

    assert (changes.until, changes.has_more) == (1, False)
    assert not changes.accounts
    assert not changes.movements


def test_only_rows_written_after_since(db: Session, user: User) -> None:
    movement = seed(db, user)
    db.commit()
    movement.title = "Colazione"
    db.flush()

    changes = pull_changes(db, user, since=1, limit=500)

    assert changes.until == 2
    assert [m.title for m in changes.movements] == ["Colazione"]
    assert changes.accounts == []


def test_a_movement_brings_only_its_live_splits(db: Session, user: User) -> None:
    movement = seed(db, user)
    db.commit()
    movement.splits[0].deleted_at = NOW
    for amount in ("-1.00", "-0.20"):
        movement.splits.append(
            Split(
                user_id=user.id,
                amount=Decimal(amount),
                currency="EUR",
                kind=SplitKind.EXPENSE,
                classified_by=ClassifiedBy.USER,
            )
        )
    db.flush()

    changes = pull_changes(db, user, since=1, limit=500)

    assert [m.id for m in changes.movements] == [movement.id]
    assert sorted(s.amount for s in changes.splits[movement.id]) == [
        Decimal("-1.00"),
        Decimal("-0.20"),
    ]


def test_deleted_rows_are_included(db: Session, user: User) -> None:
    movement = seed(db, user)
    db.commit()
    movement.deleted_at = NOW
    db.flush()

    [deleted] = pull_changes(db, user, since=1, limit=500).movements

    assert deleted.deleted_at == NOW


def test_pages_end_between_versions(db: Session, user: User) -> None:
    account = cash_account(user)
    db.add(account)
    db.flush()
    db.add(coffee(user, account))
    db.commit()  # version 1: account + movement
    for _ in range(2):
        db.add(coffee(user, account))
        db.commit()  # versions 2 and 3: one movement each

    first = pull_changes(db, user, since=0, limit=1)  # version 1 alone is over the limit
    second = pull_changes(db, user, since=first.until, limit=1)
    third = pull_changes(db, user, since=second.until, limit=1)

    assert (first.until, len(first.accounts), len(first.movements), first.has_more) == (
        1,
        1,
        1,
        True,
    )
    assert (second.until, len(second.movements), second.has_more) == (2, 1, True)
    assert (third.until, len(third.movements), third.has_more) == (3, 1, False)


def test_other_users_rows_are_not_returned(db: Session, user: User) -> None:
    other = User(base_currency="EUR")
    db.add(other)
    db.flush()
    seed(db, other)

    changes = pull_changes(db, user, since=0, limit=500)

    assert changes.movements == []
    assert changes.accounts == []


def test_a_write_still_in_progress_is_not_skipped(db: Session, engine: Engine, user: User) -> None:
    account = cash_account(user)
    db.add(account)
    db.commit()  # version 1

    with Session(engine, expire_on_commit=False) as writer:
        late = coffee(user, account)
        writer.add(late)
        writer.flush()  # version 2, not committed yet

        during = pull_changes(db, user, since=0, limit=500)
        db.rollback()  # end the read, as a request would
        writer.commit()

    after = pull_changes(db, user, since=during.until, limit=500)

    assert during.until == 1
    assert during.movements == []
    assert [m.id for m in after.movements] == [late.id]


def test_events_reach_the_devices(db: Session, user: User) -> None:
    event = Event(user_id=user.id, name="Amsterdam", start_date=dt.date(2026, 5, 1))
    db.add(event)
    db.flush()

    changes = pull_changes(db, user, since=0, limit=500)

    assert [(e.id, e.name, e.start_date) for e in changes.events] == [
        (event.id, "Amsterdam", dt.date(2026, 5, 1))
    ]
