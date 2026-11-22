"""A refund says which expenses it pays back: allocations travel inside the refund split."""

import datetime as dt
from decimal import Decimal
from uuid import UUID, uuid7

from sqlalchemy import select
from sqlalchemy.orm import Session

from spiccioli.db.models import Account, Movement, RefundAllocation, Split, User
from spiccioli.domain.advances import AdvanceMode, Allocation
from spiccioli.domain.movement import ClassifiedBy, MovementStatus, Origin, Review, SplitKind
from spiccioli.services.changes import pull_changes
from spiccioli.services.mutations import Outcome, Rejection, ReplaceSplits, SplitDraft
from spiccioli.services.push import apply_mutations
from tests.conftest import NOW
from tests.db.factories import cash_account
from tests.services.test_push import push


def movement(db: Session, user: User, account: Account, amount: str) -> Movement:
    moved = Movement(
        user_id=user.id,
        account_id=account.id,
        date=dt.date(2026, 11, 20),
        amount=Decimal(amount),
        currency="EUR",
        base_amount=Decimal(amount),
        description="Cena" if amount.startswith("-") else "Marco",
        status=MovementStatus.BOOKED,
        origin=Origin.MANUAL,
        review=Review.NEW,
    )
    moved.splits.append(
        Split(
            user_id=user.id,
            amount=Decimal(amount),
            currency="EUR",
            kind=SplitKind.EXPENSE if amount.startswith("-") else None,
            classified_by=ClassifiedBy.USER,
            advance_mode=AdvanceMode.EQUAL_SPLIT if amount.startswith("-") else None,
            advance_parts=4 if amount.startswith("-") else None,
        )
    )
    db.add(moved)
    db.flush()
    return moved


def dinner_and_refund(db: Session, user: User) -> tuple[Split, Movement]:
    account = cash_account(user)
    db.add(account)
    db.flush()
    dinner = movement(db, user, account, "-100.00")
    return dinner.splits[0], movement(db, user, account, "75.00")


def refund(
    paid_back: Movement, *allocations: Allocation, split_id: UUID | None = None
) -> ReplaceSplits:
    split = SplitDraft(
        split_id or paid_back.splits[0].id,
        paid_back.amount,
        SplitKind.REFUND,
        ClassifiedBy.USER,
        allocations=allocations,
    )
    return ReplaceSplits(uuid7(), paid_back.id, paid_back.version, (split,))


def rows(db: Session) -> list[RefundAllocation]:
    return list(db.scalars(select(RefundAllocation).order_by(RefundAllocation.created_at)))


def test_a_refund_matched_to_an_expense_keeps_the_allocation(db: Session, user: User) -> None:
    expense, back = dinner_and_refund(db, user)

    [result] = push(db, user, refund(back, Allocation(expense.id, Decimal("75"))))

    assert result.outcome is Outcome.APPLIED
    [row] = rows(db)
    assert (row.refund_split_id, row.expense_split_id) == (back.splits[0].id, expense.id)
    assert (row.amount, row.currency) == (Decimal("75"), "EUR")


def test_the_allocation_reaches_the_other_device_with_its_refund(db: Session, user: User) -> None:
    expense, back = dinner_and_refund(db, user)
    push(db, user, refund(back, Allocation(expense.id, Decimal("75"))))

    changes = pull_changes(db, user, since=0, limit=100)

    [allocation] = changes.allocations[back.splits[0].id]
    assert (allocation.expense_split_id, allocation.amount) == (expense.id, Decimal("75"))


def test_changing_only_an_allocation_resends_the_refund(db: Session, user: User) -> None:
    expense, back = dinner_and_refund(db, user)
    push(db, user, refund(back, Allocation(expense.id, Decimal("50"))))
    db.commit()
    before = back.version

    [result] = push(db, user, refund(back, Allocation(expense.id, Decimal("75"))))

    assert result.outcome is Outcome.APPLIED
    [row] = rows(db)
    assert row.amount == Decimal("75")
    assert back.splits[0].version == back.version > before
    assert result.splits_version == back.version


def test_a_pair_matched_again_keeps_its_row(db: Session, user: User) -> None:
    expense, back = dinner_and_refund(db, user)
    push(db, user, refund(back, Allocation(expense.id, Decimal("75"))))
    [first] = rows(db)

    push(db, user, refund(back))
    assert first.deleted_at == NOW
    push(db, user, refund(back, Allocation(expense.id, Decimal("70"))))

    [again] = rows(db)
    assert again.id == first.id
    assert (again.deleted_at, again.amount) == (None, Decimal("70"))


def test_the_same_refund_twice_is_applied_once(db: Session, user: User) -> None:
    expense, back = dinner_and_refund(db, user)
    mutation = refund(back, Allocation(expense.id, Decimal("75")))
    push(db, user, mutation)
    db.commit()
    version = back.version

    [again] = push(db, user, mutation)

    assert again.outcome is Outcome.APPLIED
    assert back.version == version
    assert len(rows(db)) == 1


def test_a_refund_that_is_no_longer_one_loses_its_allocations(db: Session, user: User) -> None:
    expense, back = dinner_and_refund(db, user)
    push(db, user, refund(back, Allocation(expense.id, Decimal("75"))))
    income = SplitDraft(back.splits[0].id, back.amount, SplitKind.INCOME, ClassifiedBy.USER)

    push(db, user, ReplaceSplits(uuid7(), back.id, back.version, (income,)))

    [row] = rows(db)
    assert row.deleted_at == NOW


def test_only_a_refund_has_allocations(db: Session, user: User) -> None:
    expense, back = dinner_and_refund(db, user)
    income = SplitDraft(
        back.splits[0].id,
        back.amount,
        SplitKind.INCOME,
        ClassifiedBy.USER,
        allocations=(Allocation(expense.id, Decimal("75")),),
    )

    [result] = push(db, user, ReplaceSplits(uuid7(), back.id, back.version, (income,)))

    assert result.rejection is Rejection.ALLOCATION_NOT_ON_REFUND


def test_a_refund_pays_back_no_more_than_it_is(db: Session, user: User) -> None:
    expense, back = dinner_and_refund(db, user)

    [result] = push(db, user, refund(back, Allocation(expense.id, Decimal("75.01"))))

    assert result.rejection is Rejection.ALLOCATIONS_EXCEED_REFUND
    assert rows(db) == []


def test_an_allocation_of_zero_is_rejected(db: Session, user: User) -> None:
    expense, back = dinner_and_refund(db, user)

    [result] = push(db, user, refund(back, Allocation(expense.id, Decimal("0"))))

    assert result.rejection is Rejection.BAD_ALLOCATION


def test_a_refund_pays_back_only_a_live_expense_of_mine(db: Session, user: User) -> None:
    expense, back = dinner_and_refund(db, user)
    other = User(base_currency="EUR")
    db.add(other)
    db.flush()
    account = cash_account(other)
    db.add(account)
    db.flush()
    theirs = movement(db, other, account, "-10.00").splits[0]
    expense.deleted_at = NOW
    db.flush()

    results = apply_mutations(
        db,
        user,
        [
            refund(back, Allocation(theirs.id, Decimal("5"))),
            refund(back, Allocation(expense.id, Decimal("5"))),
            refund(back, Allocation(uuid7(), Decimal("5"))),
            refund(back, Allocation(back.splits[0].id, Decimal("5"))),  # not an expense
        ],
        now=NOW,
    )

    assert {r.rejection for r in results} == {Rejection.ALLOCATION_TARGET_NOT_EXPENSE}


def test_one_refund_pays_back_two_expenses(db: Session, user: User) -> None:
    """Case 8: Marco gives back 230 €, 200 € for the hotel and 30 € for the dinner."""
    account = cash_account(user)
    db.add(account)
    db.flush()
    hotel = movement(db, user, account, "-400.00").splits[0]
    dinner = movement(db, user, account, "-60.00").splits[0]
    back = movement(db, user, account, "230.00")

    [result] = push(
        db,
        user,
        refund(
            back,
            Allocation(hotel.id, Decimal("200")),
            Allocation(dinner.id, Decimal("30")),
        ),
    )

    assert result.outcome is Outcome.APPLIED
    assert {(r.expense_split_id, r.amount) for r in rows(db)} == {
        (hotel.id, Decimal("200")),
        (dinner.id, Decimal("30")),
    }


def test_an_advance_does_not_stop_its_expense_being_paid_back(db: Session, user: User) -> None:
    expense, back = dinner_and_refund(db, user)
    assert expense.advance_mode is AdvanceMode.EQUAL_SPLIT  # the dinner was divided by 4

    [result] = push(db, user, refund(back, Allocation(expense.id, Decimal("75"))))

    assert result.outcome is Outcome.APPLIED
