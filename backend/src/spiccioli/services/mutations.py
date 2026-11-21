"""What devices push through POST /v1/changes, and what the server answers for each edit.

Every mutation sets a value ("title is X", "the splits are these"), so applying it twice is the
same as once: a device that lost the answer just sends the batch again. `push.py` applies them.
"""

from dataclasses import dataclass
from decimal import Decimal
from enum import StrEnum
from uuid import UUID

from spiccioli.domain.categories import CategoryKind
from spiccioli.domain.movement import ClassifiedBy, Review, SplitKind
from spiccioli.domain.rules import RuleDirection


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


@dataclass(frozen=True, slots=True)
class ReplaceSplits:
    id: UUID
    movement_id: UUID
    base_splits_version: int  # the block the device edited
    splits: tuple[SplitDraft, ...]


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
    sure: bool


@dataclass(frozen=True, slots=True)
class DeleteRule:
    id: UUID
    rule_id: UUID


type MovementMutation = SetTitle | SetReview | ReplaceSplits
type RuleMutation = UpsertRule | DeleteRule
type Mutation = MovementMutation | UpsertCategory | RuleMutation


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
