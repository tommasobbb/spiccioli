"""Who owes me travels inside the expense's advance; who sent a refund, on the refund split."""

from decimal import Decimal
from uuid import UUID, uuid7

from sqlalchemy import select
from sqlalchemy.orm import Session

from spiccioli.db.models import AdvanceDebtor, Movement, Split, User
from spiccioli.domain.advances import Advance, AdvanceMode, Allocation, Debtor
from spiccioli.domain.movement import ClassifiedBy, SplitKind
from spiccioli.services.changes import pull_changes
from spiccioli.services.mutations import (
    Outcome,
    Rejection,
    ReplaceSplits,
    SplitDraft,
    UpsertPerson,
)
from tests.services.test_push import push
from tests.services.test_push_refunds import dinner_and_refund


def person(db: Session, user: User, name: str) -> UUID:
    created = UpsertPerson(uuid7(), uuid7(), name)
    push(db, user, created)
    return created.person_id


def owed(expense: Split, base: int, *debtors: Debtor, parts: int = 4) -> ReplaceSplits:
    advance = Advance(AdvanceMode.EQUAL_SPLIT, parts=parts, debtors=debtors)
    split = SplitDraft(
        expense.id, expense.amount, SplitKind.EXPENSE, ClassifiedBy.USER, advance=advance
    )
    return ReplaceSplits(uuid7(), expense.movement_id, base, (split,))


def from_person(back: Movement, sender: UUID, *allocations: Allocation) -> ReplaceSplits:
    split = SplitDraft(
        back.splits[0].id,
        back.amount,
        SplitKind.REFUND,
        ClassifiedBy.USER,
        allocations=allocations,
        person_id=sender,
    )
    return ReplaceSplits(uuid7(), back.id, back.version, (split,))


def live_rows(db: Session) -> list[AdvanceDebtor]:
    return list(
        db.scalars(
            select(AdvanceDebtor)
            .where(AdvanceDebtor.deleted_at.is_(None))
            .order_by(AdvanceDebtor.position)
        )
    )


def test_debtors_are_saved_in_the_order_i_listed_them(db: Session, user: User) -> None:
    expense, _ = dinner_and_refund(db, user)
    marco, luca = person(db, user, "Marco"), person(db, user, "Luca")

    [result] = push(
        db, user, owed(expense, expense.version, Debtor(luca, Decimal("30")), Debtor(marco))
    )

    assert result.outcome is Outcome.APPLIED
    assert [(r.person_id, r.expected_share) for r in live_rows(db)] == [
        (luca, Decimal("30")),
        (marco, None),
    ]


def test_debtors_reach_the_other_device_inside_the_advance(db: Session, user: User) -> None:
    expense, _ = dinner_and_refund(db, user)
    marco = person(db, user, "Marco")
    push(db, user, owed(expense, expense.version, Debtor(marco)))

    changes = pull_changes(db, user, since=0, limit=100)

    assert [d.person_id for d in changes.debtors[expense.id]] == [marco]


def test_a_person_left_out_and_listed_again_keeps_their_row(db: Session, user: User) -> None:
    expense, _ = dinner_and_refund(db, user)
    marco = person(db, user, "Marco")
    [first] = push(db, user, owed(expense, expense.version, Debtor(marco)))
    [second] = push(db, user, owed(expense, first.splits_version or 0))
    assert live_rows(db) == []

    push(db, user, owed(expense, second.splits_version or 0, Debtor(marco, Decimal("10"))))

    rows = list(db.scalars(select(AdvanceDebtor)))
    assert [(r.person_id, r.expected_share, r.deleted_at) for r in rows] == [
        (marco, Decimal("10"), None)
    ]


def test_changing_only_a_share_resends_the_expense(db: Session, user: User) -> None:
    expense, _ = dinner_and_refund(db, user)
    marco = person(db, user, "Marco")
    [first] = push(db, user, owed(expense, expense.version, Debtor(marco)))
    db.commit()  # one version per transaction

    [second] = push(
        db, user, owed(expense, first.splits_version or 0, Debtor(marco, Decimal("20")))
    )

    assert second.outcome is Outcome.APPLIED
    assert (second.splits_version or 0) > (first.splits_version or 0)


def test_the_same_debtors_twice_change_nothing(db: Session, user: User) -> None:
    expense, _ = dinner_and_refund(db, user)
    marco = person(db, user, "Marco")
    [first] = push(db, user, owed(expense, expense.version, Debtor(marco)))

    [again] = push(db, user, owed(expense, first.splits_version or 0, Debtor(marco)))

    assert again.splits_version == first.splits_version


def test_a_debtor_must_be_a_person_of_mine(db: Session, user: User) -> None:
    expense, _ = dinner_and_refund(db, user)

    [result] = push(db, user, owed(expense, expense.version, Debtor(uuid7())))

    assert result.rejection is Rejection.PERSON_NOT_FOUND


def test_debtors_that_make_no_sense_are_rejected(db: Session, user: User) -> None:
    expense, _ = dinner_and_refund(db, user)
    marco, luca = person(db, user, "Marco"), person(db, user, "Luca")

    [result] = push(db, user, owed(expense, expense.version, Debtor(marco), Debtor(luca), parts=2))

    assert result.rejection is Rejection.BAD_DEBTORS


def test_a_refund_says_who_sent_it(db: Session, user: User) -> None:
    expense, back = dinner_and_refund(db, user)
    marco = person(db, user, "Marco")

    [result] = push(db, user, from_person(back, marco, Allocation(expense.id, Decimal("25"))))

    assert result.outcome is Outcome.APPLIED
    changes = pull_changes(db, user, since=0, limit=100)
    [synced] = changes.splits[back.id]
    assert synced.person_id == marco


def test_only_a_refund_says_who_sent_it(db: Session, user: User) -> None:
    expense, _ = dinner_and_refund(db, user)
    marco = person(db, user, "Marco")
    split = SplitDraft(
        expense.id, expense.amount, SplitKind.EXPENSE, ClassifiedBy.USER, person_id=marco
    )

    [result] = push(
        db, user, ReplaceSplits(uuid7(), expense.movement_id, expense.version, (split,))
    )

    assert result.rejection is Rejection.PERSON_NOT_ON_REFUND
