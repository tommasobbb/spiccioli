"""Every write to a synced row gets the owner's next version, in commit order."""

import datetime as dt
import threading
from decimal import Decimal

import pytest
from sqlalchemy import Engine, select
from sqlalchemy.orm import Session

from spiccioli.crypto import Cipher
from spiccioli.db.models import Account, Movement, Split, User
from spiccioli.db.versioning import SyncedRowDeletedError
from spiccioli.domain.account import AccountType, Feed
from spiccioli.domain.movement import ClassifiedBy, MovementStatus, Origin, Review, SplitKind
from spiccioli.providers.fake import FAKE_ACCOUNT, FakeProvider, sample_row
from tests.conftest import NOW
from tests.services.test_sync import connect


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


def change_seq(db: Session, user: User) -> int:
    return db.scalars(select(User.change_seq).where(User.id == user.id)).one()


def test_one_transaction_gets_one_version_for_all_its_rows(db: Session, user: User) -> None:
    movement = seed(db, user)  # two flushes, same transaction

    [split] = movement.splits
    account = db.get_one(Account, movement.account_id)
    assert account.version == movement.version == split.version == 1
    assert change_seq(db, user) == 1


def test_the_next_transaction_gets_the_next_version(db: Session, user: User) -> None:
    movement = seed(db, user)
    db.commit()

    movement.title = "Colazione"
    db.flush()

    assert movement.version == 2
    assert db.get_one(Account, movement.account_id).version == 1  # untouched rows keep theirs


def test_changing_a_split_resends_its_movement(db: Session, user: User) -> None:
    movement = seed(db, user)
    db.commit()

    movement.splits[0].kind = SplitKind.EXPENSE
    db.flush()

    assert movement.splits[0].version == movement.version == 2


def test_setting_the_same_value_is_not_a_change(db: Session, user: User) -> None:
    movement = seed(db, user)
    db.commit()

    movement.description = "Caffe"
    db.flush()

    assert movement.version == 1
    assert change_seq(db, user) == 1


def test_soft_delete_is_a_change(db: Session, user: User) -> None:
    movement = seed(db, user)
    db.commit()

    movement.deleted_at = NOW
    db.flush()

    assert movement.version == 2


def test_hard_delete_of_a_synced_row_is_refused(db: Session, user: User) -> None:
    movement = seed(db, user)
    db.commit()

    db.delete(movement.splits[0])
    with pytest.raises(SyncedRowDeletedError):
        db.flush()


def test_each_user_has_its_own_counter(db: Session, user: User) -> None:
    other = User(base_currency="EUR")
    db.add(other)
    db.flush()
    seed(db, user)
    db.commit()

    other_movement = seed(db, other)

    assert other_movement.version == 1
    assert change_seq(db, user) == 1


def test_bank_sync_stamps_what_it_writes(
    db: Session, provider: FakeProvider, cipher: Cipher, user: User
) -> None:
    provider.transactions[FAKE_ACCOUNT.uid] = [
        sample_row("r1", "5.00", NOW.date() - dt.timedelta(days=1), "Bar")
    ]

    connection = connect(db, provider, cipher, user)

    [movement] = db.scalars(select(Movement)).all()
    assert connection.version >= 1
    assert movement.version >= 1
    assert movement.splits[0].version == movement.version
    assert change_seq(db, user) >= movement.version


def test_writers_for_the_same_user_wait_and_commit_in_version_order(
    db: Session, engine: Engine, user: User
) -> None:
    account = cash_account(user)
    db.add(account)
    db.commit()  # account: version 1. `db` also empties the database after the test.

    first = Session(engine, expire_on_commit=False)
    first.add(coffee(user, account))
    first.flush()  # takes version 2 and holds the lock on the user

    second_version: list[int] = []

    def second_writer() -> None:
        with Session(engine, expire_on_commit=False) as second:
            movement = coffee(user, account)
            second.add(movement)
            second.flush()  # blocks until `first` ends
            second.commit()
            second_version.append(movement.version)

    thread = threading.Thread(target=second_writer)
    thread.start()
    thread.join(timeout=0.5)
    assert thread.is_alive(), "the second writer should wait for the first"

    first.commit()
    first.close()
    thread.join(timeout=5)

    assert second_version == [3]
