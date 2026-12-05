"""Device edits (POST /v1/changes): apply a batch of mutations in order.

Titles and reviews are last writer wins. Splits are a block guarded by the version the device
started from: if another device changed them since, the edit is a conflict and the server's
block wins. The block's version (`splits_version`) changes only when the splits do, so a new
title or the bank settling the movement is not a conflict. Categories are last writer wins too:
a device sends the whole category. Devices write meaning only: facts stay the server's, except
for movements nobody else knows about (typed by me, or the generated half of a transfer).
"""

import datetime as dt
from collections.abc import Iterable, Sequence
from decimal import ROUND_HALF_UP, Decimal
from uuid import UUID

from sqlalchemy import select, update
from sqlalchemy.orm import Session

from spiccioli.db.models import (
    Account,
    AdvanceDebtor,
    Category,
    Movement,
    RefundAllocation,
    Split,
    User,
)
from spiccioli.domain.account import AccountType, Feed
from spiccioli.domain.accrual import Accrual, check_accrual
from spiccioli.domain.advances import (
    Advance,
    Allocation,
    Debtor,
    check_advance,
    check_allocations,
)
from spiccioli.domain.categories import CategoryNode, check_category, clean_name
from spiccioli.domain.errors import CurrencyMismatchError, SplitsDoNotAddUpError
from spiccioli.domain.money import Money
from spiccioli.domain.movement import (
    MovementStatus,
    Origin,
    Review,
    SplitKind,
    check_splits_add_up,
    check_transfer_accounts,
    check_transfer_amount,
)
from spiccioli.domain.rates import CENT, MissingRateError, to_base
from spiccioli.services.accounts import add_balance_snapshot, rename_account, upsert_account
from spiccioli.services.changes import splits_versions
from spiccioli.services.events import (
    delete_event,
    live_event_ids,
    movements_with_event,
    upsert_event,
)
from spiccioli.services.merge import merge_movements, unmerge_facts, unmerged_amount
from spiccioli.services.mutations import (
    AddBalanceSnapshot,
    DeleteEvent,
    DeleteMovement,
    DeleteRule,
    DismissSuggestion,
    LinkTransfer,
    ManualFacts,
    MergeMovements,
    Mutation,
    MutationResult,
    Outcome,
    Rejection,
    RenameAccount,
    ReplaceSplits,
    SetHomeCards,
    SetReview,
    SetTitle,
    SetTrackingStart,
    SplitDraft,
    UnlinkTransfer,
    UnmergeMovements,
    UpsertAccount,
    UpsertCategory,
    UpsertEvent,
    UpsertGeneratedMovement,
    UpsertManualMovement,
    UpsertPerson,
    UpsertRule,
)
from spiccioli.services.people import live_person_ids, upsert_person
from spiccioli.services.preferences import set_home_cards, set_tracking_start
from spiccioli.services.rates import rates_for
from spiccioli.services.rules import delete_rule, upsert_rule
from spiccioli.services.suggestions import dismiss_suggestion, link_transfer, unlink_transfer


def apply_mutations(
    session: Session, user: User, mutations: Sequence[Mutation], *, now: dt.datetime
) -> list[MutationResult]:
    """Apply a device's batch in order, in the caller's transaction. One result per mutation."""
    batch = _Batch(session, user, now)
    return [batch.apply(mutation) for mutation in mutations]


class _Batch:
    def __init__(self, session: Session, user: User, now: dt.datetime) -> None:
        self.session = session
        self.user = user
        self.now = now
        # The block version each movement had before this batch: a later mutation in the same
        # batch was built on top of an earlier one from the same device, not a conflict.
        self.base_versions: dict[UUID, int] = {}

    def apply(self, mutation: Mutation) -> MutationResult:
        match mutation:
            case UpsertCategory():
                return self._upsert_category(mutation)
            case UpsertPerson():
                return upsert_person(self.session, self.user, mutation)
            case UpsertEvent():
                return upsert_event(self.session, self.user, mutation, now=self.now)
            case DeleteEvent():
                return self._delete_event(mutation)
            case UpsertRule():
                return upsert_rule(self.session, self.user, mutation, now=self.now)
            case DeleteRule():
                return delete_rule(self.session, self.user, mutation, now=self.now)
            case UpsertAccount():
                return upsert_account(self.session, self.user, mutation, now=self.now)
            case RenameAccount():
                return rename_account(self.session, self.user, mutation)
            case AddBalanceSnapshot():
                return add_balance_snapshot(self.session, self.user, mutation, now=self.now)
            case UpsertManualMovement():
                return self._upsert_manual_movement(mutation)
            case UpsertGeneratedMovement():
                return self._upsert_generated_movement(mutation)
            case MergeMovements():
                return merge_movements(self.session, self.user, mutation, now=self.now)
            case UnmergeMovements():
                return self._unmerge(mutation)
            case DismissSuggestion():
                return dismiss_suggestion(self.session, self.user, mutation, now=self.now)
            case LinkTransfer():
                return link_transfer(self.session, self.user, mutation, now=self.now)
            case UnlinkTransfer():
                return unlink_transfer(self.session, self.user, mutation, now=self.now)
            case SetTrackingStart():
                return set_tracking_start(self.session, self.user, mutation)
            case SetHomeCards():
                return set_home_cards(self.session, self.user, mutation)
        movement = self._live_movement(mutation.movement_id)
        if movement is None:
            return MutationResult(mutation.id, Outcome.REJECTED, Rejection.NOT_FOUND)
        match mutation:
            case SetTitle(title=title):
                movement.title = (title or "").strip() or None
            case SetReview(review=review):
                movement.review = review
            case ReplaceSplits():
                return self._replace_splits(movement, mutation)
            case DeleteMovement():
                return self._delete_movement(movement, mutation)
        return MutationResult(mutation.id, Outcome.APPLIED)

    def _replace_splits(self, movement: Movement, mutation: ReplaceSplits) -> MutationResult:
        if movement.origin is Origin.GENERATED:  # it follows the split it mirrors
            return MutationResult.rejected(mutation.id, Rejection.GENERATED)
        current = {split.id: split for split in self._live_splits(movement.id)}
        if _same_block(current.values(), mutation.splits):  # e.g. a batch sent twice
            return self._applied(mutation.id, movement.id)
        problem = self._check_block(
            movement.id,
            movement.account_id,
            Money(movement.amount, movement.currency),
            mutation.base_splits_version,
            mutation.splits,
            current.keys(),
            base_ratio=_base_ratio(movement),
        )
        if problem is not None:
            return MutationResult(mutation.id, problem[0], problem[1])
        self._write_splits(movement, mutation.splits, current)
        return self._applied(mutation.id, movement.id)

    def _check_block(
        self,
        movement_id: UUID,
        account_id: UUID,
        amount: Money,
        base_splits_version: int,
        drafts: Sequence[SplitDraft],
        current_ids: Iterable[UUID],
        *,
        base_ratio: Decimal = Decimal(1),
    ) -> tuple[Outcome, Rejection | None] | None:
        """Why this block of a movement on `account_id` cannot replace the current one, if it
        cannot: built on a block that changed since (conflict), or not adding up to `amount`,
        or pointing to splits of another movement, to categories or accounts that are gone, or
        with an advance that is not on an expense or makes no sense, or matching a refund to
        something that is not an expense of mine, or naming people or events that are not mine,
        or an event on something that is not an expense or a refund, or an accrual on a transfer
        or that makes no sense, or to the wrong transfer accounts (rejected).
        `base_ratio` turns an amount of the movement into the base currency, where allocations
        are."""
        if movement_id not in self.base_versions:
            self.base_versions[movement_id] = splits_versions(self.session, [movement_id]).get(
                movement_id, 0
            )
        if self.base_versions[movement_id] != base_splits_version:
            return Outcome.CONFLICT, None
        try:
            check_splits_add_up(amount, [Money(d.amount, amount.currency) for d in drafts])
        except SplitsDoNotAddUpError, CurrencyMismatchError:
            return Outcome.REJECTED, Rejection.SPLITS_DO_NOT_ADD_UP
        if self._belong_elsewhere({d.id for d in drafts} - set(current_ids)):
            return Outcome.REJECTED, Rejection.SPLIT_OF_ANOTHER_MOVEMENT
        category_ids = {d.category_id for d in drafts if d.category_id is not None}
        if any(self._live_category(c) is None for c in category_ids):
            return Outcome.REJECTED, Rejection.CATEGORY_NOT_FOUND
        for d in drafts:
            advance_problem = check_advance(d.kind, d.advance) if d.advance else None
            if advance_problem is not None:
                return Outcome.REJECTED, Rejection(advance_problem.value)
            allocation_problem = check_allocations(
                d.kind, d.amount * base_ratio, d.allocations, d.person_id
            )
            if allocation_problem is not None:
                return Outcome.REJECTED, Rejection(allocation_problem.value)
            accrual_problem = check_accrual(d.kind, d.accrual) if d.accrual else None
            if accrual_problem is not None:
                return Outcome.REJECTED, Rejection(accrual_problem.value)
        people = {d.person_id for d in drafts if d.person_id is not None} | {
            debtor.person_id for d in drafts if d.advance for debtor in d.advance.debtors
        }
        if live_person_ids(self.session, self.user, people) != people:
            return Outcome.REJECTED, Rejection.PERSON_NOT_FOUND
        if any(d.event_id is not None and d.kind not in _EVENT_KINDS for d in drafts):
            return Outcome.REJECTED, Rejection.EVENT_NOT_ON_THIS_KIND
        events = {d.event_id for d in drafts if d.event_id is not None}
        if live_event_ids(self.session, self.user, events) != events:
            return Outcome.REJECTED, Rejection.EVENT_NOT_FOUND
        targets_paid_back = {a.expense_split_id for d in drafts for a in d.allocations}
        if not self._live_expenses(targets_paid_back):
            return Outcome.REJECTED, Rejection.ALLOCATION_TARGET_NOT_EXPENSE
        transfers = check_transfer_accounts(
            account_id, [(d.kind, d.transfer_account_id) for d in drafts]
        )
        if transfers is not None:
            return Outcome.REJECTED, Rejection(transfers.value)
        targets = {d.transfer_account_id for d in drafts if d.transfer_account_id is not None}
        if any(self._live_account(a) is None for a in targets):
            return Outcome.REJECTED, Rejection.ACCOUNT_NOT_FOUND
        for d in drafts:
            arrived = check_transfer_amount(
                Money(d.amount, amount.currency), d.transfer_amount, self._arrives_in(d)
            )
            if arrived is not None:
                return Outcome.REJECTED, Rejection(arrived.value)
        return None

    def _arrives_in(self, draft: SplitDraft) -> str | None:
        """The currency of the manual account a split moves money to, if it does."""
        if draft.transfer_account_id is None:
            return None
        target = self._live_account(draft.transfer_account_id)
        return target.currency if target is not None and target.feed is Feed.MANUAL else None

    def _write_splits(
        self, movement: Movement, drafts: Sequence[SplitDraft], current: dict[UUID, Split]
    ) -> None:
        current = dict(current)
        for draft in drafts:
            split = current.pop(draft.id, None)
            if split is None:
                split = Split(
                    id=draft.id,
                    user_id=self.user.id,
                    movement=movement,
                    currency=movement.currency,
                )
                self.session.add(split)
            split.amount = draft.amount
            split.kind = draft.kind
            split.classified_by = draft.classified_by
            split.category_id = draft.category_id
            split.transfer_account_id = draft.transfer_account_id
            split.transfer_amount = draft.transfer_amount
            split.person_id = draft.person_id
            split.event_id = draft.event_id
            split.accrual_start = draft.accrual.start if draft.accrual else None
            split.accrual_months = draft.accrual.months if draft.accrual else None
            _write_advance(split, draft.advance)
            self._write_debtors(split, draft.advance.debtors if draft.advance else ())
            self._write_allocations(split, draft.allocations)
        for removed in current.values():
            removed.deleted_at = self.now
            self._write_debtors(removed, ())
            self._write_allocations(removed, ())

    def _write_debtors(self, expense: Split, debtors: Sequence[Debtor]) -> None:
        """Like allocations: each person keeps their row, deleted when left out, back to life
        when listed again."""
        rows = {row.person_id: row for row in expense.debtors}
        for position, debtor in enumerate(debtors):
            row = rows.get(debtor.person_id)
            if row is None:
                row = AdvanceDebtor(user_id=self.user.id, split=expense, person_id=debtor.person_id)
                self.session.add(row)
            if row.position != position:
                row.position = position
            if row.expected_share != debtor.expected_share:
                row.expected_share = debtor.expected_share
            if row.deleted_at is not None:
                row.deleted_at = None
        wanted = {d.person_id for d in debtors}
        for row in rows.values():
            if row.person_id not in wanted and row.deleted_at is None:
                row.deleted_at = self.now

    def _write_allocations(self, refund: Split, allocations: Sequence[Allocation]) -> None:
        """Each pair keeps its row: changed in place, deleted when left out, back to life when
        matched again."""
        rows = {row.expense_split_id: row for row in refund.allocations}
        wanted = {a.expense_split_id: a.amount for a in allocations}
        for expense_split_id, amount in wanted.items():
            row = rows.get(expense_split_id)
            if row is None:
                row = RefundAllocation(
                    user_id=self.user.id,
                    refund_split=refund,
                    expense_split_id=expense_split_id,
                    currency=self.user.base_currency,
                )
                self.session.add(row)
            if row.amount != amount:
                row.amount = amount
            if row.deleted_at is not None:
                row.deleted_at = None
        for row in rows.values():
            if row.expense_split_id not in wanted and row.deleted_at is None:
                row.deleted_at = self.now

    def _applied(self, mutation_id: UUID, movement_id: UUID) -> MutationResult:
        self.session.flush()  # stamps the new block version
        version = splits_versions(self.session, [movement_id])[movement_id]
        return MutationResult(mutation_id, Outcome.APPLIED, splits_version=version)

    # --- movements I typed ------------------------------------------------------------------

    def _upsert_manual_movement(self, mutation: UpsertManualMovement) -> MutationResult:
        facts = mutation.facts
        account = self.session.get(Account, facts.account_id)
        if account is None or account.user_id != self.user.id or account.deleted_at is not None:
            return MutationResult.rejected(mutation.id, Rejection.ACCOUNT_NOT_FOUND)
        movement = self.session.get(Movement, mutation.movement_id)
        if movement is not None:
            if movement.user_id != self.user.id or movement.deleted_at is not None:
                return MutationResult.rejected(mutation.id, Rejection.NOT_FOUND)
            if movement.origin is not Origin.MANUAL or movement.source_record_id is not None:
                return MutationResult.rejected(mutation.id, Rejection.NOT_MANUAL)
        current = {split.id: split for split in self._live_splits(movement.id)} if movement else {}
        if (
            movement is not None
            and _same_facts(movement, facts)
            and _same_block(current.values(), mutation.splits)
        ):
            return self._applied(mutation.id, movement.id)  # e.g. a batch sent twice
        try:
            base_amount = self._typed_base_amount(movement, account, facts)
        except MissingRateError:
            return MutationResult.rejected(mutation.id, Rejection.MISSING_RATE)
        problem = self._check_block(
            mutation.movement_id,
            account.id,
            Money(facts.amount, account.currency),
            mutation.base_splits_version,
            mutation.splits,
            current.keys(),
            base_ratio=_ratio(facts.amount, base_amount),
        )
        if problem is not None:
            return MutationResult(mutation.id, problem[0], problem[1])

        if movement is None:
            movement = self._new_movement(mutation.movement_id, Origin.MANUAL)
        _write_facts(movement, account, facts, base_amount, currency=account.currency)
        self._write_splits(movement, mutation.splits, current)
        return self._applied(mutation.id, movement.id)

    def _typed_base_amount(
        self, movement: Movement | None, account: Account, facts: ManualFacts
    ) -> Decimal:
        """What a typed amount is worth in the base currency, with the rate of its payment date.
        Kept while amount, date and account stay: a new description does not move it to a rate
        published since. Raises MissingRateError."""
        if movement is not None and (movement.account_id, movement.date, movement.amount) == (
            facts.account_id,
            facts.date,
            facts.amount,
        ):
            return movement.base_amount
        typed = Money(facts.amount, account.currency)
        rates = rates_for(self.session, {account.currency}, facts.date, facts.date)
        return to_base(typed, facts.date, self.user.base_currency, rates).amount

    # --- separating a merge -----------------------------------------------------------------

    def _unmerge(self, mutation: UnmergeMovements) -> MutationResult:
        """Facts go back to where they were (merge.py), and each movement gets the block the
        device sent: the survivor's built on the version it had, the merged one's from nothing
        (its splits went with the merge, no device could have changed them since)."""
        survivor = self._live_movement(mutation.survivor_id)
        merged = self.session.get(Movement, mutation.merged_id)
        if survivor is None or merged is None or merged.user_id != self.user.id:
            return MutationResult.rejected(mutation.id, Rejection.NOT_FOUND)
        if merged.merged_into is None and merged.deleted_at is None:
            if _same_block(self._live_splits(survivor.id), mutation.survivor_splits) and (
                _same_block(self._live_splits(merged.id), mutation.merged_splits)
            ):
                return self._applied(mutation.id, survivor.id)  # e.g. a batch sent twice
            return MutationResult.rejected(mutation.id, Rejection.NOT_MERGED)
        if merged.merged_into != survivor.id:
            return MutationResult.rejected(mutation.id, Rejection.NOT_MERGED)

        current = {split.id: split for split in self._live_splits(survivor.id)}
        problem = self._check_block(
            survivor.id,
            survivor.account_id,
            Money(unmerged_amount(survivor), survivor.currency),
            mutation.base_splits_version,
            mutation.survivor_splits,
            current.keys(),
            base_ratio=_base_ratio(survivor),
        ) or self._check_block(
            merged.id,
            merged.account_id,
            Money(
                survivor.amount if survivor.manual_facts is not None else merged.amount,
                merged.currency,
            ),
            splits_versions(self.session, [merged.id]).get(merged.id, 0),
            mutation.merged_splits,
            (),
        )
        if problem is not None:
            return MutationResult(mutation.id, problem[0], problem[1])

        unmerge_facts(self.session, self.user, survivor, merged, now=self.now)
        self._write_splits(survivor, mutation.survivor_splits, current)
        self._write_splits(merged, mutation.merged_splits, {})
        return self._applied(mutation.id, survivor.id)

    # --- the generated half of a transfer to a manual account or a wallet --------------------

    def _upsert_generated_movement(self, mutation: UpsertGeneratedMovement) -> MutationResult:
        facts = mutation.facts
        account = self._live_account(facts.account_id)
        if account is None:
            return MutationResult.rejected(mutation.id, Rejection.ACCOUNT_NOT_FOUND)
        if not _takes_generated_halves(account):
            return MutationResult.rejected(mutation.id, Rejection.NOT_MANUAL)
        source = self._live_movement(mutation.transfer_with)
        if source is None:
            return MutationResult.rejected(mutation.id, Rejection.NOT_FOUND)
        # The half is in the manual account's currency: the source's, or another one when the
        # transfer split says what arrived (100 € out, 108.10 USD in). A wallet has no currency
        # of its own (PayPal's is `XXX`): its half is in the base currency, like its movements,
        # and so must the source be.
        currency = account.currency if account.feed is Feed.MANUAL else self.user.base_currency
        if account.feed is not Feed.MANUAL and source.currency != currency:
            return MutationResult.rejected(mutation.id, Rejection.UNSUPPORTED_CURRENCY)
        mirrored = self._mirrored_split(source, account, facts.amount, mutation.splits)
        if mirrored is None:
            return MutationResult.rejected(mutation.id, Rejection.NO_TRANSFER_SPLIT)
        base_amount = _mirrored_base_amount(source, -mirrored.amount)
        movement = self.session.get(Movement, mutation.movement_id)
        if movement is not None:
            if movement.user_id != self.user.id:
                return MutationResult.rejected(mutation.id, Rejection.NOT_FOUND)
            if movement.origin is not Origin.GENERATED:
                return MutationResult.rejected(mutation.id, Rejection.NOT_GENERATED)
        deleted = movement is not None and movement.deleted_at is not None
        if movement is not None and deleted:
            # A half deleted when its transfer went elsewhere, wanted again: its ids come from
            # the split's, so the device asks for the same one, knowing nothing of the deleted
            # block. It comes back with its splits (still deleted until every check passes).
            current = {split.id: split for split in self._all_splits(movement.id)}
            self.base_versions[movement.id] = mutation.base_splits_version
        else:
            current = (
                {split.id: split for split in self._live_splits(movement.id)} if movement else {}
            )
        if (
            movement is not None
            and movement.transfer_with == source.id
            and source.transfer_with == movement.id
            and _same_facts(movement, facts)
            and movement.base_amount == base_amount  # the bank may have changed the source
            and _same_block(current.values(), mutation.splits)
        ):
            return self._applied(mutation.id, movement.id)  # e.g. both devices generated it
        problem = self._check_block(
            mutation.movement_id,
            account.id,
            Money(facts.amount, currency),
            mutation.base_splits_version,
            mutation.splits,
            current.keys(),
        )
        if problem is not None:
            return MutationResult(mutation.id, problem[0], problem[1])

        if movement is None:
            movement = self._new_movement(mutation.movement_id, Origin.GENERATED)
        if deleted:
            movement.deleted_at = None
            for split in current.values():
                split.deleted_at = None
        _write_facts(movement, account, facts, base_amount, currency=currency)
        movement.transfer_with = source.id
        self.session.flush()  # the half exists before the source points to it (foreign key)
        source.transfer_with = movement.id  # the two halves point to each other
        self._write_splits(movement, mutation.splits, current)
        return self._applied(mutation.id, movement.id)

    def _mirrored_split(
        self, source: Movement, account: Account, amount: Decimal, drafts: Sequence[SplitDraft]
    ) -> Split | None:
        """The transfer split of `source` a half of `amount` on `account` mirrors, if the half is
        a transfer back: the split moves the opposite amount to `account` or, between two
        currencies, says that `amount` arrived there."""
        if not all(
            d.kind is SplitKind.TRANSFER and d.transfer_account_id == source.account_id
            for d in drafts
        ):
            return None
        between_currencies = account.feed is Feed.MANUAL and account.currency != source.currency
        for split in self._live_splits(source.id):
            arrived = split.transfer_amount if between_currencies else -split.amount
            if (
                split.kind is SplitKind.TRANSFER
                and split.transfer_account_id == account.id
                and arrived == amount
            ):
                return split
        return None

    def _new_movement(self, movement_id: UUID, origin: Origin) -> Movement:
        movement = Movement(
            id=movement_id,
            user_id=self.user.id,
            origin=origin,
            review=Review.SEEN,  # I just typed it, or it follows what I said: nothing to look at
            status=MovementStatus.BOOKED,
        )
        self.session.add(movement)
        return movement

    def _delete_event(self, mutation: DeleteEvent) -> MutationResult:
        # The device takes the event off its own copy of these blocks at once: an edit it makes
        # next, later in this batch, is built on top of this delete, not a conflict.
        affected = movements_with_event(self.session, self.user, mutation.event_id)
        for movement_id, version in splits_versions(self.session, affected).items():
            self.base_versions.setdefault(movement_id, version)
        return delete_event(self.session, self.user, mutation, now=self.now)

    def _delete_movement(self, movement: Movement, mutation: DeleteMovement) -> MutationResult:
        typed = movement.origin is Origin.MANUAL and movement.source_record_id is None
        if not typed and movement.origin is not Origin.GENERATED:
            return MutationResult.rejected(mutation.id, Rejection.NOT_MANUAL)
        movement.deleted_at = self.now
        for split in self._live_splits(movement.id):
            split.deleted_at = self.now
        self.session.execute(  # the other half no longer has one
            update(Movement)
            .where(Movement.user_id == self.user.id, Movement.transfer_with == movement.id)
            .values(transfer_with=None)
            .execution_options(synchronize_session="fetch")
        )
        return MutationResult.applied(mutation.id)

    def _upsert_category(self, mutation: UpsertCategory) -> MutationResult:
        category = self.session.get(Category, mutation.category_id)
        if category is not None and self._live_category(category.id) is None:
            return MutationResult(mutation.id, Outcome.REJECTED, Rejection.NOT_FOUND)
        parent = None
        if mutation.parent_id is not None:
            parent = self._live_category(mutation.parent_id)
            if parent is None:
                return MutationResult(mutation.id, Outcome.REJECTED, Rejection.PARENT_NOT_FOUND)
        name = clean_name(mutation.name)
        problem = check_category(
            CategoryNode(mutation.category_id, mutation.kind, mutation.parent_id),
            name=name,
            is_default=category is not None and category.key is not None,
            previous=_node(category) if category is not None else None,
            parent=_node(parent) if parent is not None else None,
            has_children=self._has_children(mutation.category_id),
        )
        if problem is not None:
            return MutationResult(mutation.id, Outcome.REJECTED, Rejection(problem.value))

        if category is None:
            category = Category(id=mutation.category_id, user_id=self.user.id, kind=mutation.kind)
            self.session.add(category)
        category.parent_id = mutation.parent_id
        category.name = name
        category.position = mutation.position
        category.symbol = mutation.symbol
        category.color = mutation.color
        if not mutation.archived:
            category.archived_at = None
        elif category.archived_at is None:
            category.archived_at = self.now
        self.session.flush()  # a split later in the batch may use it
        return MutationResult(mutation.id, Outcome.APPLIED)

    def _live_category(self, category_id: UUID) -> Category | None:
        category = self.session.get(Category, category_id)
        if category is None or category.user_id != self.user.id or category.deleted_at:
            return None
        return category

    def _has_children(self, category_id: UUID) -> bool:
        child = select(Category.id).where(
            Category.parent_id == category_id, Category.deleted_at.is_(None)
        )
        return self.session.scalar(child.limit(1)) is not None

    def _live_account(self, account_id: UUID) -> Account | None:
        account = self.session.get(Account, account_id)
        if account is None or account.user_id != self.user.id or account.deleted_at:
            return None
        return account

    def _live_movement(self, movement_id: UUID) -> Movement | None:
        movement = self.session.get(Movement, movement_id)
        if movement is None or movement.user_id != self.user.id or movement.deleted_at:
            return None
        return movement

    def _all_splits(self, movement_id: UUID) -> list[Split]:
        """Deleted ones too."""
        return list(self.session.scalars(select(Split).where(Split.movement_id == movement_id)))

    def _live_splits(self, movement_id: UUID) -> list[Split]:
        return list(
            self.session.scalars(
                select(Split).where(Split.movement_id == movement_id, Split.deleted_at.is_(None))
            )
        )

    def _live_expenses(self, split_ids: set[UUID]) -> bool:
        """Whether every one of `split_ids` is a live expense split of mine."""
        if not split_ids:
            return True
        found = self.session.scalars(
            select(Split.id).where(
                Split.id.in_(split_ids),
                Split.user_id == self.user.id,
                Split.deleted_at.is_(None),
                Split.kind == SplitKind.EXPENSE,
            )
        )
        return set(found) == split_ids

    def _belong_elsewhere(self, new_ids: set[UUID]) -> bool:
        """A "new" split id that already exists: another movement's, or a deleted one."""
        if not new_ids:
            return False
        return (
            self.session.scalar(select(Split.id).where(Split.id.in_(new_ids)).limit(1)) is not None
        )


# What an event counts: what I spent and what came back of it, never a transfer or an income.
_EVENT_KINDS = frozenset({SplitKind.EXPENSE, SplitKind.REFUND})


def _same_block(current: Iterable[Split], drafts: Sequence[SplitDraft]) -> bool:
    def key(split: Split | SplitDraft) -> tuple[object, ...]:
        return (
            split.id,
            split.amount,
            split.kind,
            split.classified_by,
            split.category_id,
            split.transfer_account_id,
            split.transfer_amount,
            split.person_id,
            split.event_id,
            _accrual(split) if isinstance(split, Split) else split.accrual,
            _advance(split) if isinstance(split, Split) else split.advance,
            _allocations(split) if isinstance(split, Split) else frozenset(split.allocations),
        )

    return {key(s) for s in current} == {key(d) for d in drafts}


def _accrual(split: Split) -> Accrual | None:
    if split.accrual_start is None or split.accrual_months is None:
        return None
    return Accrual(split.accrual_start, split.accrual_months)


def _advance(split: Split) -> Advance | None:
    if split.advance_mode is None:
        return None
    return Advance(
        split.advance_mode,
        split.advance_parts,
        split.advance_my_part,
        split.advance_closed_on,
        live_debtors(split),
    )


def live_debtors(split: Split) -> tuple[Debtor, ...]:
    """Who owes me on this split, in the order I listed them."""
    rows = sorted((row for row in split.debtors if row.deleted_at is None), key=_position)
    return tuple(Debtor(row.person_id, row.expected_share) for row in rows)


def _position(row: AdvanceDebtor) -> int:
    return row.position


def _allocations(split: Split) -> frozenset[Allocation]:
    return frozenset(
        Allocation(row.expense_split_id, row.amount)
        for row in split.allocations
        if row.deleted_at is None
    )


def _base_ratio(movement: Movement) -> Decimal:
    """What one unit of the movement's currency is worth in the base currency, for it."""
    return _ratio(movement.amount, movement.base_amount)


def _ratio(amount: Decimal, base_amount: Decimal) -> Decimal:
    if amount == 0 or base_amount == amount:
        return Decimal(1)
    return base_amount / amount


def _mirrored_base_amount(source: Movement, amount: Decimal) -> Decimal:
    """The base value of a generated half that mirrors `amount` of the source (the opposite of
    its transfer split, in the source's currency): that share of the source's value, so the
    transfer adds up to zero in the base currency too, whatever currency the half is in."""
    ratio = _base_ratio(source)
    return amount if ratio == 1 else (amount * ratio).quantize(CENT, ROUND_HALF_UP)


def _write_advance(split: Split, advance: Advance | None) -> None:
    split.advance_mode = advance.mode if advance else None
    split.advance_parts = advance.parts if advance else None
    split.advance_my_part = advance.my_part if advance else None
    split.advance_closed_on = advance.closed_on if advance else None


def _same_facts(movement: Movement, facts: ManualFacts) -> bool:
    return (
        movement.account_id,
        movement.date,
        movement.amount,
        movement.counterparty,
        movement.description,
    ) == (
        facts.account_id,
        facts.date,
        facts.amount,
        (facts.counterparty or "").strip() or None,
        facts.description.strip(),
    )


def _takes_generated_halves(account: Account) -> bool:
    """A manual account (cash), or a wallet fed by the bank: PayPal never reports the top-up
    from a card, so its half is generated like cash's (case 3)."""
    return account.feed is Feed.MANUAL or (
        account.feed is Feed.BANK and account.type is AccountType.WALLET
    )


def _write_facts(
    movement: Movement,
    account: Account,
    facts: ManualFacts,
    base_amount: Decimal,
    *,
    currency: str,
) -> None:
    movement.account_id = account.id
    movement.date = facts.date
    movement.booking_date = facts.date  # cash is "booked" the moment it leaves my hand
    movement.amount = facts.amount
    movement.currency = currency
    movement.base_amount = base_amount
    movement.counterparty = (facts.counterparty or "").strip() or None
    movement.description = facts.description.strip()


def _node(category: Category) -> CategoryNode:
    return CategoryNode(category.id, category.kind, category.parent_id)
