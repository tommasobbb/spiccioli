"""What devices push through POST /v1/changes, and what the server answers for each edit.

Every mutation sets a value ("title is X", "the splits are these"), so applying it twice is the
same as once: a device that lost the answer just sends the batch again. `push.py` applies them.
"""

import datetime as dt
from dataclasses import dataclass
from decimal import Decimal
from enum import StrEnum
from uuid import UUID

from spiccioli.domain.account import AccountType
from spiccioli.domain.accrual import Accrual
from spiccioli.domain.advances import Advance, Allocation
from spiccioli.domain.categories import CategoryKind
from spiccioli.domain.movement import ClassifiedBy, Review, SplitKind
from spiccioli.domain.rules import RuleDirection
from spiccioli.domain.suggestions import SuggestionKind


@dataclass(frozen=True, slots=True)
class SetTitle:
    id: UUID  # the mutation's id, created on the device
    movement_id: UUID
    title: str | None


@dataclass(frozen=True, slots=True)
class SetReview:
    id: UUID
    movement_id: UUID
    review: Review


@dataclass(frozen=True, slots=True)
class SplitDraft:
    id: UUID  # created on the device for a new split; the existing id to change one
    amount: Decimal  # in the movement's currency
    kind: SplitKind | None
    classified_by: ClassifiedBy
    category_id: UUID | None = None
    transfer_account_id: UUID | None = None  # only for a transfer: the other account
    advance: Advance | None = None  # only on an expense I paid for others too
    allocations: tuple[Allocation, ...] = ()  # only on a refund: the expenses it pays back
    person_id: UUID | None = None  # only on a refund: who sent it
    event_id: UUID | None = None  # only on an expense or a refund: the trip it belongs to
    # Only on a transfer to a manual account in another currency: what arrived there, in its
    # currency, opposite sign (-92.30 € out, 100 USD in). The generated half takes it.
    transfer_amount: Decimal | None = None
    # Only on an expense, an income or a refund: the months it counts in (the yearly car tax).
    accrual: Accrual | None = None


@dataclass(frozen=True, slots=True)
class ReplaceSplits:
    id: UUID
    movement_id: UUID
    base_splits_version: int  # the block the device edited
    splits: tuple[SplitDraft, ...]


@dataclass(frozen=True, slots=True)
class UpsertPerson:
    """A person, new (id created on the device) or renamed. Last writer wins."""

    id: UUID
    person_id: UUID
    name: str


@dataclass(frozen=True, slots=True)
class UpsertEvent:
    """The whole event, new (id created on the device) or changed. Last writer wins.
    An archived event stays on the splits that have it; a deleted one leaves them."""

    id: UUID
    event_id: UUID
    name: str
    start_date: dt.date | None
    end_date: dt.date | None
    archived: bool


@dataclass(frozen=True, slots=True)
class DeleteEvent:
    """The event goes away and every split that had it is left without one."""

    id: UUID
    event_id: UUID


@dataclass(frozen=True, slots=True)
class UpsertCategory:
    """The whole category: a new one (id created on the device) or the new value of one."""

    id: UUID
    category_id: UUID
    parent_id: UUID | None
    kind: CategoryKind
    name: str | None  # None keeps a default category's translated name
    position: int
    archived: bool
    symbol: str | None = None  # None = the app's default look
    color: str | None = None


@dataclass(frozen=True, slots=True)
class UpsertRule:
    """The whole rule, new or changed. Last writer wins. Rules run on the device only."""

    id: UUID
    rule_id: UUID
    position: int
    text: str | None
    account_id: UUID | None
    direction: RuleDirection
    amount_min: Decimal | None  # on the absolute base amount
    amount_max: Decimal | None
    kind: SplitKind
    category_id: UUID | None
    transfer_account_id: UUID | None  # only for a transfer rule
    sure: bool


@dataclass(frozen=True, slots=True)
class DeleteRule:
    id: UUID
    rule_id: UUID


@dataclass(frozen=True, slots=True)
class UpsertAccount:
    """A manual account, new or changed (last writer wins). Its type and currency are fixed once
    created."""

    id: UUID
    account_id: UUID
    name: str | None  # None keeps a default account's translated name
    type: AccountType
    archived: bool
    tracked: bool = True  # False only for cash: withdrawals count as spent
    currency: str | None = None  # None: the base currency when created, unchanged afterwards


@dataclass(frozen=True, slots=True)
class RenameAccount:
    """The name I give any account, bank and Satispay ones too: after the import the name is
    mine, and a reconnect never overwrites it. Last writer wins; None = the default name."""

    id: UUID
    account_id: UUID
    name: str | None


@dataclass(frozen=True, slots=True)
class ManualFacts:
    """What I typed about a movement nobody else told the server about."""

    account_id: UUID
    date: dt.date
    amount: Decimal  # signed, in the account's currency
    counterparty: str | None
    description: str


@dataclass(frozen=True, slots=True)
class UpsertManualMovement:
    """A movement I typed, new or changed, with its whole split block: facts and meaning
    change together, so rule 1 holds after every mutation. Only until a source row replaces
    the facts (reconciliation): then it is a movement like any other."""

    id: UUID
    movement_id: UUID
    facts: ManualFacts
    base_splits_version: int  # 0 for a new movement
    splits: tuple[SplitDraft, ...]


@dataclass(frozen=True, slots=True)
class UpsertGeneratedMovement:
    """The other half of a transfer to a manual account (case 2: the withdrawal's 200 € on
    Cash) or to a bank-fed wallet (case 3: the card's top-up of PayPal, which PayPal never
    reports; the half is in the base currency, a wallet has none). The Core generates it from
    the transfer split of `transfer_with`, with an id derived from that split, so every device
    generates the same one (decision log, 17 Nov). It comes whole, like a typed movement, and the
    Core rewrites or deletes it when the split changes."""

    id: UUID
    movement_id: UUID
    transfer_with: UUID  # the movement whose split it mirrors
    facts: ManualFacts
    base_splits_version: int  # 0 for a new movement
    splits: tuple[SplitDraft, ...]


@dataclass(frozen=True, slots=True)
class DeleteMovement:
    """Only a movement I typed and not reconciled yet (the bank's facts are not mine to
    delete), or the generated half of a transfer that is no longer one."""

    id: UUID
    movement_id: UUID


@dataclass(frozen=True, slots=True)
class AddBalanceSnapshot:
    """A balance I counted on a manual account (\"conta i contanti\")."""

    id: UUID
    snapshot_id: UUID
    account_id: UUID
    amount: Decimal
    observed_at: dt.datetime


@dataclass(frozen=True, slots=True)
class MergeMovements:
    """The same payment ended up in two movements (rule 6): the device only marks it, the
    server writes the facts. The survivor is the one with the smaller id."""

    id: UUID
    survivor_id: UUID
    merged_id: UUID


@dataclass(frozen=True, slots=True)
class UnmergeMovements:
    """Two merged movements were not the same payment after all: separate them again. The
    server puts the facts back (the source row on the source's movement, what I typed on mine);
    the device sends what each means, as whole split blocks, so rule 1 holds right after."""

    id: UUID
    survivor_id: UUID
    merged_id: UUID
    base_splits_version: int  # the survivor's block the device edited
    survivor_splits: tuple[SplitDraft, ...]
    merged_splits: tuple[SplitDraft, ...]


@dataclass(frozen=True, slots=True)
class DismissSuggestion:
    """I said no to a suggestion (rule 7). Its id comes from the pair, so every device that
    dismisses the same suggestion sends the same row."""

    id: UUID
    suggestion_id: UUID
    kind: SuggestionKind
    a: UUID  # smaller id first
    b: UUID


@dataclass(frozen=True, slots=True)
class LinkTransfer:
    """Two movements are the halves of one transfer (both from a source: a top-up of Revolut
    from the bank). I said yes to the suggestion; the device classifies both halves itself."""

    id: UUID
    a: UUID
    b: UUID


@dataclass(frozen=True, slots=True)
class UnlinkTransfer:
    """Two halves were linked by mistake: they stop pointing to each other. What they mean
    (their splits) the device sends as usual; the "no" that keeps the pair from coming back is
    a `DismissSuggestion`. A generated half is not unlinked here: it follows its split."""

    id: UUID
    a: UUID
    b: UUID


@dataclass(frozen=True, slots=True)
class SetTrackingStart:
    """The first payment day the app shows, on every device (None = all of them).
    Last writer wins; the server makes my preferences row the first time."""

    id: UUID
    tracking_start: dt.date | None


@dataclass(frozen=True, slots=True)
class SetHomeCards:
    """The cards of my Home, in order, on every device (None = the app's own choice).
    Last writer wins, and only on this field."""

    id: UUID
    home_cards: list[str] | None


type MovementMutation = SetTitle | SetReview | ReplaceSplits
type RuleMutation = UpsertRule | DeleteRule
type AccountMutation = UpsertAccount | RenameAccount | AddBalanceSnapshot
type ManualMutation = (
    UpsertManualMovement
    | UpsertGeneratedMovement
    | DeleteMovement
    | MergeMovements
    | UnmergeMovements
)
type SuggestionMutation = DismissSuggestion | LinkTransfer | UnlinkTransfer
type Mutation = (
    MovementMutation
    | UpsertCategory
    | UpsertPerson
    | UpsertEvent
    | DeleteEvent
    | RuleMutation
    | AccountMutation
    | ManualMutation
    | SuggestionMutation
    | SetTrackingStart
    | SetHomeCards
)


class Outcome(StrEnum):
    APPLIED = "applied"
    CONFLICT = "conflict"  # someone else changed it first: the server's version wins
    REJECTED = "rejected"  # can never be applied: the device drops it


class Rejection(StrEnum):
    NOT_FOUND = "not_found"
    SPLITS_DO_NOT_ADD_UP = "splits_do_not_add_up"
    SPLIT_OF_ANOTHER_MOVEMENT = "split_of_another_movement"
    CATEGORY_NOT_FOUND = "category_not_found"
    PARENT_NOT_FOUND = "parent_not_found"
    ACCOUNT_NOT_FOUND = "account_not_found"
    NOT_MANUAL = "not_manual"  # a bank or file account, or a movement with the source's facts
    TYPE_CHANGED = "type_changed"
    TYPE_NOT_MANUAL = "type_not_manual"  # e.g. a manual "current account"
    UNTRACKED_NOT_CASH = "untracked_not_cash"  # only cash can be left untracked
    UNSUPPORTED_CURRENCY = "unsupported_currency"  # no ECB rates for it
    CURRENCY_CHANGED = "currency_changed"
    # No rate on the day of a movement in a foreign currency (or in the few days before).
    MISSING_RATE = "missing_rate"
    NOT_MERGEABLE = "not_mergeable"
    NOT_MERGED = "not_merged"  # unmerge: the two are not merged with each other
    BAD_PAIR = "bad_pair"  # a suggestion's two ids: different, smaller first
    NOT_LINKABLE = "not_linkable"  # two halves: other accounts, money going opposite ways
    ALREADY_LINKED = "already_linked"  # one of them is already half of another transfer
    # A generated half changes only through the split it mirrors.
    GENERATED = "generated"
    NOT_GENERATED = "not_generated"  # that id belongs to a movement that is not a generated half
    NO_TRANSFER_SPLIT = "no_transfer_split"  # nothing to mirror: no such transfer split
    # From domain/movement.TransferProblem and domain/rules.RuleProblem, same values.
    TRANSFER_ACCOUNT_NOT_A_TRANSFER = "transfer_account_not_a_transfer"
    TRANSFER_TO_SAME_ACCOUNT = "transfer_to_same_account"
    MORE_THAN_ONE_TRANSFER_ACCOUNT = "more_than_one_transfer_account"
    BAD_TRANSFER_AMOUNT = "bad_transfer_amount"
    # From domain/advances.AdvanceProblem, same values.
    ADVANCE_NOT_ON_EXPENSE = "advance_not_on_expense"
    BAD_ADVANCE = "bad_advance"
    BAD_DEBTORS = "bad_debtors"
    # From domain/advances.AllocationProblem, same values.
    ALLOCATION_NOT_ON_REFUND = "allocation_not_on_refund"
    BAD_ALLOCATION = "bad_allocation"
    ALLOCATIONS_EXCEED_REFUND = "allocations_exceed_refund"
    PERSON_NOT_ON_REFUND = "person_not_on_refund"
    # A debtor or a refund's sender that is not a person of mine still there.
    PERSON_NOT_FOUND = "person_not_found"
    # A split's event that is not an event of mine still there.
    EVENT_NOT_FOUND = "event_not_found"
    EVENT_NOT_ON_THIS_KIND = "event_not_on_this_kind"  # only an expense or a refund
    # From domain/accrual.AccrualProblem, same values.
    ACCRUAL_NOT_ON_THIS_KIND = "accrual_not_on_this_kind"  # only an expense, income or refund
    BAD_ACCRUAL = "bad_accrual"
    INVALID_DATES = "invalid_dates"  # an event that ends before it starts
    # A refund pays back only an expense of mine that is still there.
    ALLOCATION_TARGET_NOT_EXPENSE = "allocation_target_not_expense"
    # From domain/categories.CategoryProblem, same values.
    TOO_DEEP = "too_deep"
    KIND_CHANGED = "kind_changed"
    KIND_MISMATCH_PARENT = "kind_mismatch_parent"
    NAME_REQUIRED = "name_required"
    # From domain/rules.RuleProblem, same values.
    NO_CONDITION = "no_condition"
    BAD_AMOUNT_RANGE = "bad_amount_range"


@dataclass(frozen=True, slots=True)
class MutationResult:
    id: UUID
    outcome: Outcome
    rejection: Rejection | None = None
    splits_version: int | None = None  # after an applied ReplaceSplits: the device's new base

    @classmethod
    def applied(cls, mutation_id: UUID) -> MutationResult:
        return cls(mutation_id, Outcome.APPLIED)

    @classmethod
    def rejected(cls, mutation_id: UUID, why: Rejection) -> MutationResult:
        return cls(mutation_id, Outcome.REJECTED, why)
