"""Separating a merge (rule 6: "the facts I typed are kept, to split again"): the facts go back
where they were, and each movement gets the split block the device sends."""

import datetime as dt
from decimal import Decimal
from uuid import UUID, uuid7

from sqlalchemy.orm import Session

from spiccioli.db.models import Account, Movement, User
from spiccioli.domain.movement import ClassifiedBy, MovementStatus, Origin, SplitKind
from spiccioli.services.changes import pull_changes, splits_versions
from spiccioli.services.mutations import (
    LinkTransfer,
    MergeMovements,
    Outcome,
    Rejection,
    ReplaceSplits,
    SplitDraft,
    UnmergeMovements,
)
from tests.services.test_push import live_splits, push
from tests.services.test_push_manual import DAY, bank_account, from_bank, typed
from tests.services.test_push_suggestions import revolut


def mine(amount: str, split_id: UUID | None = None) -> SplitDraft:
    return SplitDraft(split_id or uuid7(), Decimal(amount), SplitKind.EXPENSE, ClassifiedBy.USER)


def unclassified(amount: str) -> SplitDraft:
    return SplitDraft(uuid7(), Decimal(amount), None, ClassifiedBy.AUTO)


def version(db: Session, movement_id: UUID) -> int:
    return splits_versions(db, [movement_id])[movement_id]


def typed_then_bank(db: Session, user: User) -> tuple[Account, Movement, Movement, UUID]:
    """A dinner I typed for 30 €, merged with a 33 € row from the bank: my split followed the
    bank's amount (rule 1), as the device does when it merges."""
    account = bank_account(db, user)
    created = typed(account, "-30.00")
    push(db, user, created)
    split_id = created.splits[0].id
    bank = from_bank(db, user, account, "-33.00")
    survivor = db.get_one(Movement, created.movement_id)
    push(
        db,
        user,
        MergeMovements(uuid7(), survivor.id, bank.id),
        ReplaceSplits(uuid7(), survivor.id, version(db, survivor.id), (mine("-33.00", split_id),)),
    )
    return account, survivor, bank, split_id


def unmerge(
    db: Session,
    user: User,
    survivor: Movement,
    merged: Movement,
    survivor_splits: tuple[SplitDraft, ...],
    merged_splits: tuple[SplitDraft, ...],
    *,
    base: int | None = None,
) -> UnmergeMovements:
    return UnmergeMovements(
        uuid7(),
        survivor.id,
        merged.id,
        version(db, survivor.id) if base is None else base,
        survivor_splits,
        merged_splits,
    )


# --- I typed it first: the survivor is mine ---------------------------------------------------


def test_my_movement_gets_my_facts_back_and_the_bank_its_row(db: Session, user: User) -> None:
    _, survivor, bank, split_id = typed_then_bank(db, user)
    source_record_id = survivor.source_record_id

    [result] = push(
        db,
        user,
        unmerge(db, user, survivor, bank, (mine("-30.00", split_id),), (unclassified("-33.00"),)),
    )

    assert result.outcome is Outcome.APPLIED
    assert result.splits_version == version(db, survivor.id)
    assert (survivor.source_record_id, survivor.manual_facts) == (None, None)
    assert (survivor.amount, survivor.counterparty, survivor.date) == (
        Decimal("-30.00"),
        "Bar",
        DAY,
    )
    assert (survivor.base_amount, survivor.status) == (Decimal("-30.00"), MovementStatus.BOOKED)
    assert survivor.origin is Origin.MANUAL
    [split] = live_splits(db, survivor)
    assert (split.id, split.amount, split.classified_by) == (
        split_id,
        Decimal("-30.00"),
        ClassifiedBy.USER,
    )
    assert (bank.merged_into, bank.deleted_at) == (None, None)
    assert bank.source_record_id == source_record_id
    assert (bank.amount, bank.counterparty) == (Decimal("-33.00"), "BAR MARIO SRL")
    [neutral] = live_splits(db, bank)
    assert (neutral.kind, neutral.classified_by) == (None, ClassifiedBy.AUTO)


def test_the_bank_row_takes_the_facts_it_settled_to_during_the_merge(
    db: Session, user: User
) -> None:
    _, survivor, bank, split_id = typed_then_bank(db, user)
    survivor.description = "Bar Mario Milano"  # the bank enriched the row after the merge
    survivor.booking_date = DAY + dt.timedelta(days=4)
    db.flush()

    push(
        db,
        user,
        unmerge(db, user, survivor, bank, (mine("-30.00", split_id),), (unclassified("-33.00"),)),
    )

    assert (bank.description, bank.booking_date) == ("Bar Mario Milano", DAY + dt.timedelta(days=4))
    assert survivor.description == "Caffè"


def test_a_link_between_two_bank_rows_goes_back_to_the_bank_row(db: Session, user: User) -> None:
    account = bank_account(db, user)
    created = typed(account, "-50.00")
    push(db, user, created)
    out = from_bank(db, user, account, "-50.00")
    top_up = from_bank(db, user, revolut(db, user), "50.00")
    push(db, user, LinkTransfer(uuid7(), out.id, top_up.id))
    survivor = db.get_one(Movement, created.movement_id)
    push(db, user, MergeMovements(uuid7(), survivor.id, out.id))
    assert (survivor.transfer_with, top_up.transfer_with) == (top_up.id, survivor.id)

    [result] = push(
        db,
        user,
        unmerge(
            db, user, survivor, out, (mine("-50.00", created.splits[0].id),), (mine("-50.00"),)
        ),
    )

    assert result.outcome is Outcome.APPLIED
    assert (out.transfer_with, top_up.transfer_with) == (top_up.id, out.id)
    assert survivor.transfer_with is None


# --- the bank's row came first: the survivor is the bank's ------------------------------------


def test_the_bank_row_survived_my_movement_comes_back_with_its_facts(
    db: Session, user: User
) -> None:
    account = bank_account(db, user)
    bank = from_bank(db, user, account, "-33.00")
    created = typed(account, "-30.00")
    push(db, user, created)
    merged = db.get_one(Movement, created.movement_id)
    copy = mine("-33.00")  # the device copied my meaning onto the bank's row
    push(
        db,
        user,
        MergeMovements(uuid7(), bank.id, merged.id),
        ReplaceSplits(uuid7(), bank.id, version(db, bank.id), (copy,)),
    )
    back = mine("-30.00")

    [result] = push(db, user, unmerge(db, user, bank, merged, (unclassified("-33.00"),), (back,)))

    assert result.outcome is Outcome.APPLIED
    assert (merged.merged_into, merged.deleted_at, merged.source_record_id) == (None, None, None)
    assert (merged.amount, merged.counterparty) == (Decimal("-30.00"), "Bar")
    assert [s.id for s in live_splits(db, merged)] == [back.id]
    [neutral] = live_splits(db, bank)
    assert neutral.kind is None
    assert bank.source_record_id is not None
    assert bank.counterparty == "BAR MARIO SRL"


# --- what the server refuses ------------------------------------------------------------------


def test_each_block_must_add_up_to_its_own_amount(db: Session, user: User) -> None:
    _, survivor, bank, split_id = typed_then_bank(db, user)

    [result] = push(
        db,
        user,
        unmerge(db, user, survivor, bank, (mine("-33.00", split_id),), (unclassified("-33.00"),)),
    )

    assert result.rejection is Rejection.SPLITS_DO_NOT_ADD_UP
    assert bank.merged_into == survivor.id  # nothing moved
    assert survivor.source_record_id is not None


def test_splits_changed_on_another_device_are_a_conflict(db: Session, user: User) -> None:
    _, survivor, bank, split_id = typed_then_bank(db, user)
    stale = version(db, survivor.id) - 1

    [result] = push(
        db,
        user,
        unmerge(
            db,
            user,
            survivor,
            bank,
            (mine("-30.00", split_id),),
            (unclassified("-33.00"),),
            base=stale,
        ),
    )

    assert result.outcome is Outcome.CONFLICT
    assert bank.merged_into == survivor.id


def test_sending_the_same_unmerge_twice_is_harmless(db: Session, user: User) -> None:
    _, survivor, bank, split_id = typed_then_bank(db, user)
    once = unmerge(db, user, survivor, bank, (mine("-30.00", split_id),), (unclassified("-33.00"),))

    results = push(db, user, once, once)

    assert [r.outcome for r in results] == [Outcome.APPLIED, Outcome.APPLIED]


def test_two_movements_that_are_not_merged_are_not_separated(db: Session, user: User) -> None:
    account = bank_account(db, user)
    created = typed(account, "-30.00")
    push(db, user, created)
    bank = from_bank(db, user, account, "-30.00")
    survivor = db.get_one(Movement, created.movement_id)

    [result] = push(
        db, user, unmerge(db, user, survivor, bank, (mine("-30.00"),), (unclassified("-30.00"),))
    )

    assert result.rejection is Rejection.NOT_MERGED


# --- what the devices see ---------------------------------------------------------------------


def test_the_survivor_says_what_it_is_merged_with_and_what_i_typed(db: Session, user: User) -> None:
    _, survivor, bank, split_id = typed_then_bank(db, user)

    changes = pull_changes(db, user, since=0, limit=500)

    part = changes.merges[survivor.id]
    assert (part.merged_id, part.amount, part.counterparty, part.date) == (
        bank.id,
        Decimal("-30.00"),
        "Bar",
        DAY,
    )

    push(
        db,
        user,
        unmerge(db, user, survivor, bank, (mine("-30.00", split_id),), (unclassified("-33.00"),)),
    )
    assert pull_changes(db, user, since=0, limit=500).merges == {}


def test_a_merge_always_reaches_the_devices_even_when_no_fact_moved(
    db: Session, user: User
) -> None:
    account = bank_account(db, user)
    bank = from_bank(db, user, account, "-30.00")
    created = typed(account, "-30.00")
    push(db, user, created)
    db.commit()
    before = pull_changes(db, user, since=0, limit=500).until

    push(db, user, MergeMovements(uuid7(), bank.id, created.movement_id))
    db.commit()

    changes = pull_changes(db, user, since=before, limit=500)
    assert bank.id in {m.id for m in changes.movements}
    assert changes.merges[bank.id].merged_id == created.movement_id
