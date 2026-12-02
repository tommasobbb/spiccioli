"""Pushing device edits: set-a-value mutations, idempotent, splits guarded as one block."""

from decimal import Decimal
from uuid import UUID, uuid7

from sqlalchemy import select
from sqlalchemy.orm import Session

from spiccioli.db.models import Movement, Split, User
from spiccioli.domain.movement import ClassifiedBy, Review, SplitKind
from spiccioli.services.changes import pull_changes, splits_versions
from spiccioli.services.mutations import (
    Mutation,
    MutationResult,
    Outcome,
    Rejection,
    ReplaceSplits,
    SetReview,
    SetTitle,
    SplitDraft,
)
from spiccioli.services.push import apply_mutations
from tests.conftest import NOW
from tests.db.factories import seed


def push(db: Session, user: User, *mutations: Mutation) -> list[MutationResult]:
    results = apply_mutations(db, user, mutations, now=NOW)
    db.flush()
    return results


def draft(amount: str, split_id: UUID | None = None) -> SplitDraft:
    return SplitDraft(split_id or uuid7(), Decimal(amount), SplitKind.EXPENSE, ClassifiedBy.USER)


def replace(movement: Movement, *drafts: SplitDraft, base: int = 1) -> ReplaceSplits:
    return ReplaceSplits(uuid7(), movement.id, base, drafts)


def live_splits(db: Session, movement: Movement) -> list[Split]:
    return list(
        db.scalars(
            select(Split)
            .where(Split.movement_id == movement.id, Split.deleted_at.is_(None))
            .order_by(Split.amount)
        )
    )


def test_set_title_writes_only_the_title(db: Session, user: User) -> None:
    movement = seed(db, user)

    [result] = push(db, user, SetTitle(uuid7(), movement.id, "  Colazione "))

    assert result.outcome is Outcome.APPLIED
    assert movement.title == "Colazione"
    assert movement.amount == Decimal("-1.20")


def test_an_empty_title_clears_it(db: Session, user: User) -> None:
    movement = seed(db, user)
    movement.title = "Colazione"

    push(db, user, SetTitle(uuid7(), movement.id, "   "))

    assert movement.title is None


def test_set_review_marks_the_movement_seen(db: Session, user: User) -> None:
    movement = seed(db, user)

    [result] = push(db, user, SetReview(uuid7(), movement.id, Review.SEEN))

    assert result.outcome is Outcome.APPLIED
    assert movement.review is Review.SEEN


def test_the_same_title_twice_changes_nothing(db: Session, user: User) -> None:
    movement = seed(db, user)
    db.commit()
    push(db, user, SetTitle(uuid7(), movement.id, "Colazione"))
    db.commit()

    push(db, user, SetTitle(uuid7(), movement.id, "Colazione"))

    assert movement.version == 2


def test_another_users_movement_is_not_found(db: Session, user: User) -> None:
    other = User(base_currency="EUR")
    db.add(other)
    db.flush()
    theirs = seed(db, other)

    [result] = push(db, user, SetTitle(uuid7(), theirs.id, "mine"))

    assert (result.outcome, result.rejection) == (Outcome.REJECTED, Rejection.NOT_FOUND)
    assert theirs.title is None


def test_a_deleted_movement_is_not_found(db: Session, user: User) -> None:
    movement = seed(db, user)
    movement.deleted_at = NOW

    [result] = push(db, user, SetReview(uuid7(), movement.id, Review.SEEN))

    assert result.rejection is Rejection.NOT_FOUND


def test_replace_splits_swaps_the_whole_block(db: Session, user: User) -> None:
    movement = seed(db, user)
    db.commit()
    [old] = movement.splits

    [result] = push(db, user, replace(movement, draft("-1.00"), draft("-0.20")))

    assert result.outcome is Outcome.APPLIED
    assert [s.amount for s in live_splits(db, movement)] == [Decimal("-1.00"), Decimal("-0.20")]
    assert old.deleted_at == NOW
    assert result.splits_version == splits_versions(db, [movement.id])[movement.id] == 2


def test_an_existing_split_is_changed_in_place(db: Session, user: User) -> None:
    movement = seed(db, user)
    db.commit()
    [split] = movement.splits

    push(db, user, replace(movement, draft("-1.20", split.id)))

    assert live_splits(db, movement) == [split]
    assert split.kind is SplitKind.EXPENSE
    assert split.classified_by is ClassifiedBy.USER


def test_a_confirm_is_taken_back_by_a_new_edit(db: Session, user: User) -> None:
    """The app's "Annulla" after a sync: the same split back to automatic, the movement new."""
    movement = seed(db, user)
    movement.review = Review.NEW
    db.flush()
    [split] = live_splits(db, movement)
    before = SplitDraft(split.id, split.amount, SplitKind.EXPENSE, ClassifiedBy.AUTO)
    mine = SplitDraft(split.id, split.amount, SplitKind.EXPENSE, ClassifiedBy.USER)
    base = splits_versions(db, [movement.id])[movement.id]
    [confirmed, _] = push(
        db,
        user,
        replace(movement, mine, base=base),
        SetReview(uuid7(), movement.id, Review.SEEN),
    )
    assert confirmed.splits_version is not None

    results = push(
        db,
        user,
        replace(movement, before, base=confirmed.splits_version),
        SetReview(uuid7(), movement.id, Review.NEW),
    )

    assert [r.outcome for r in results] == [Outcome.APPLIED, Outcome.APPLIED]
    assert movement.review is Review.NEW
    assert [s.classified_by for s in live_splits(db, movement)] == [ClassifiedBy.AUTO]


def test_a_batch_sent_twice_is_applied_once(db: Session, user: User) -> None:
    movement = seed(db, user)
    db.commit()
    mutation = replace(movement, draft("-1.00"), draft("-0.20"))
    push(db, user, mutation)
    db.commit()  # the answer got lost: the device sends the same batch again

    [again] = push(db, user, mutation)

    assert (again.outcome, again.splits_version) == (Outcome.APPLIED, 2)
    assert len(live_splits(db, movement)) == 2
    assert movement.version == 2


def test_splits_changed_by_another_device_are_a_conflict(db: Session, user: User) -> None:
    movement = seed(db, user)
    db.commit()
    push(db, user, replace(movement, draft("-1.20")))  # the Mac, first
    db.commit()

    [result] = push(db, user, replace(movement, draft("-1.00"), draft("-0.20"), base=1))

    assert result.outcome is Outcome.CONFLICT
    assert len(live_splits(db, movement)) == 1


def test_a_new_title_elsewhere_is_not_a_split_conflict(db: Session, user: User) -> None:
    movement = seed(db, user)
    db.commit()
    push(db, user, SetTitle(uuid7(), movement.id, "Colazione"))  # the Mac
    db.commit()

    [result] = push(db, user, replace(movement, draft("-1.00"), draft("-0.20"), base=1))

    assert result.outcome is Outcome.APPLIED


def test_later_edits_in_the_same_batch_build_on_earlier_ones(db: Session, user: User) -> None:
    movement = seed(db, user)
    db.commit()

    results = push(
        db,
        user,
        replace(movement, draft("-1.00"), draft("-0.20")),
        replace(movement, draft("-1.20")),
    )

    assert [r.outcome for r in results] == [Outcome.APPLIED, Outcome.APPLIED]
    assert [s.amount for s in live_splits(db, movement)] == [Decimal("-1.20")]


def test_splits_that_do_not_add_up_are_rejected(db: Session, user: User) -> None:
    movement = seed(db, user)

    [result] = push(db, user, replace(movement, draft("-1.00")))

    assert (result.outcome, result.rejection) == (
        Outcome.REJECTED,
        Rejection.SPLITS_DO_NOT_ADD_UP,
    )
    assert [s.amount for s in live_splits(db, movement)] == [Decimal("-1.20")]


def test_a_split_of_another_movement_is_rejected(db: Session, user: User) -> None:
    movement = seed(db, user)
    other = seed(db, user)

    [result] = push(db, user, replace(movement, draft("-1.20", other.splits[0].id)))

    assert result.rejection is Rejection.SPLIT_OF_ANOTHER_MOVEMENT


def test_pull_says_which_split_block_the_device_has(db: Session, user: User) -> None:
    movement = seed(db, user)
    db.commit()
    push(db, user, SetTitle(uuid7(), movement.id, "Colazione"))

    changes = pull_changes(db, user, since=1, limit=500)

    assert changes.splits_version[movement.id] == 1  # the title moved the movement, not the block
    assert movement.version == 2
