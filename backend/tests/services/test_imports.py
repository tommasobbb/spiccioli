"""Satispay import end to end on Postgres: file → source records → movements (data model case 5)."""

import datetime as dt
from decimal import Decimal

import pytest
from sqlalchemy import select
from sqlalchemy.orm import Session

from spiccioli.db.models import Account, Movement, SourceRecord, Split, User
from spiccioli.domain.account import AccountType, DefaultAccount, Feed
from spiccioli.domain.bank_row import BankRow, RowStatus
from spiccioli.domain.money import Money
from spiccioli.domain.movement import MovementStatus
from spiccioli.services.errors import FileTooLargeError, UnsupportedFileError
from spiccioli.services.imports import MAX_IMPORT_BYTES, ImportResult, import_satispay
from spiccioli.services.ingest import ingest_rows
from tests.conftest import NOW
from tests.importers.satispay_files import FIXTURE, row, workbook

LATER = NOW + dt.timedelta(days=1)


def accounts(db: Session, user: User) -> dict[str | None, Account]:
    return {a.key: a for a in db.scalars(select(Account).where(Account.user_id == user.id))}


def live_movements(db: Session, account: Account) -> list[Movement]:
    return list(
        db.scalars(
            select(Movement)
            .where(Movement.account_id == account.id, Movement.deleted_at.is_(None))
            .order_by(Movement.date, Movement.amount)
        )
    )


def amounts(movements: list[Movement]) -> list[Decimal]:
    return [m.amount for m in movements]


def test_first_import_creates_both_accounts_and_splits_meal_vouchers(
    db: Session, user: User
) -> None:
    result = import_satispay(db, user, FIXTURE.read_bytes(), now=NOW)

    found = accounts(db, user)
    satispay = found[DefaultAccount.SATISPAY]
    vouchers = found[DefaultAccount.SATISPAY_MEAL_VOUCHERS]
    assert (satispay.type, satispay.feed, satispay.name) == (AccountType.SATISPAY, Feed.CSV, None)
    assert (vouchers.type, vouchers.feed) == (AccountType.MEAL_VOUCHERS, Feed.CSV)
    # 10 rows: one cancelled (no movement), two mixed (two movements each)
    assert result == ImportResult(new=11, updated=0, removed=0, skipped=0)
    assert amounts(live_movements(db, vouchers)) == [Decimal("-40"), Decimal("-10"), Decimal("-10")]
    assert Decimal("-1.1") in amounts(live_movements(db, satispay))
    assert len(db.scalars(select(SourceRecord)).all()) == 10  # all on the Satispay account


def test_both_parts_of_a_mixed_payment_come_from_one_source_record(db: Session, user: User) -> None:
    import_satispay(
        db, user, workbook([row("mix", "-11", balance="-1", meal_vouchers="-10")]), now=NOW
    )

    record = db.scalars(select(SourceRecord)).one()
    movements = db.scalars(select(Movement).where(Movement.source_record_id == record.id)).all()
    assert sorted(m.amount for m in movements) == [Decimal("-10"), Decimal("-1")]
    assert {m.counterparty for m in movements} == {"Bar"}
    for movement in movements:  # rule 1: born with one neutral split of its own amount
        (split,) = db.scalars(select(Split).where(Split.movement_id == movement.id))
        assert (split.amount, split.kind) == (movement.amount, None)


def test_reimporting_the_same_file_changes_nothing(db: Session, user: User) -> None:
    import_satispay(db, user, FIXTURE.read_bytes(), now=NOW)

    again = import_satispay(db, user, FIXTURE.read_bytes(), now=LATER)

    assert again == ImportResult(new=0, updated=0, removed=0, skipped=0)
    assert len(db.scalars(select(Movement)).all()) == 11


def test_overlapping_file_adds_only_new_rows_and_books_the_pending_one(
    db: Session, user: User
) -> None:
    first = [
        row("old", "-3"),
        row("hold", "-11", meal_vouchers="-10", balance="-1", status="⏳ In corso"),
    ]
    import_satispay(db, user, workbook(first), now=NOW)
    hold = select(Movement).join(SourceRecord).where(SourceRecord.entry_reference == "hold")
    hold_ids = {m.id for m in db.scalars(hold)}

    second = [
        row("hold", "-11", meal_vouchers="-10", balance="-1"),  # now approved
        row("new", "-4", serial="46346.5"),
    ]
    result = import_satispay(db, user, workbook([*first[:1], *second]), now=LATER)

    assert result == ImportResult(new=1, updated=2, removed=0, skipped=0)
    booked = db.scalars(hold).all()
    assert {m.id for m in booked} == hold_ids  # the same two movements, now booked
    assert {m.status for m in booked} == {MovementStatus.BOOKED}
    assert {m.booking_date for m in booked} == {dt.date(2026, 11, 19)}


def test_cancelled_pending_payment_removes_both_movements(db: Session, user: User) -> None:
    pending = row("hold", "-11", meal_vouchers="-10", balance="-1", status="⏳ In corso")
    import_satispay(db, user, workbook([pending]), now=NOW)

    cancelled = row("hold", "-11", meal_vouchers="-10", balance="-1", status="❌ Annullato")
    result = import_satispay(db, user, workbook([cancelled]), now=LATER)

    assert result.removed == 2
    assert db.scalars(select(Movement).where(Movement.deleted_at.is_(None))).all() == []
    assert db.scalars(select(SourceRecord)).one().status is RowStatus.REJECTED


def test_file_without_meal_vouchers_creates_only_the_satispay_account(
    db: Session, user: User
) -> None:
    import_satispay(db, user, workbook([row("coffee", "-1.2")]), now=NOW)

    assert set(accounts(db, user)) == {DefaultAccount.SATISPAY}


def test_my_manual_meal_voucher_account_is_left_alone(db: Session, user: User) -> None:
    mine = Account(
        user_id=user.id,
        name="Buoni",
        type=AccountType.MEAL_VOUCHERS,
        feed=Feed.MANUAL,
        currency="EUR",
    )
    db.add(mine)
    db.flush()

    import_satispay(db, user, FIXTURE.read_bytes(), now=NOW)

    assert live_movements(db, mine) == []
    assert mine.name == "Buoni"
    assert DefaultAccount.SATISPAY_MEAL_VOUCHERS in accounts(db, user)


def test_skipped_rows_are_counted(db: Session, user: User) -> None:
    broken = row("broken", "-5", balance="-1")  # parts do not add up

    result = import_satispay(db, user, workbook([row("ok", "-1"), broken]), now=NOW)

    assert (result.new, result.skipped) == (1, 1)


def test_a_file_with_no_rows_creates_nothing(db: Session, user: User) -> None:
    result = import_satispay(db, user, workbook([]), now=NOW)

    assert result == ImportResult(new=0, updated=0, removed=0, skipped=0)
    assert accounts(db, user) == {}


def test_unreadable_and_too_large_files_are_refused(db: Session, user: User) -> None:
    with pytest.raises(UnsupportedFileError):
        import_satispay(db, user, b"Data,Nome,Importo\n", now=NOW)
    with pytest.raises(FileTooLargeError):
        import_satispay(db, user, b"x" * (MAX_IMPORT_BYTES + 1), now=NOW)


def test_ingest_refuses_meal_vouchers_without_their_account(db: Session, user: User) -> None:
    account = Account(user_id=user.id, type=AccountType.SATISPAY, feed=Feed.CSV, currency="EUR")
    db.add(account)
    db.flush()
    paid = BankRow(
        amount=Money.parse("-10", "EUR"),
        status=RowStatus.BOOKED,
        date=NOW.date(),
        booking_date=NOW.date(),
        description="",
        meal_vouchers=Money.parse("-10", "EUR"),
    )

    with pytest.raises(ValueError, match="meal-voucher account"):
        ingest_rows(db, account, [paid], date_from=NOW.date(), now=NOW)
