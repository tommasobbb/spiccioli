"""Movements (facts on an account) and splits (what they mean to me)."""

from collections.abc import Sequence
from decimal import Decimal
from enum import StrEnum
from uuid import UUID

from spiccioli.domain.errors import SplitsDoNotAddUpError
from spiccioli.domain.money import Money


class MovementStatus(StrEnum):
    PENDING = "pending"
    BOOKED = "booked"


class Origin(StrEnum):
    """How a movement was born. Never changes, not even after reconciliation."""

    SOURCE = "source"
    MANUAL = "manual"
    GENERATED = "generated"


class Review(StrEnum):
    NEW = "new"  # da vedere
    SEEN = "seen"  # visto
    NEEDS_REVIEW = "needs_review"  # da rivedere


class SplitKind(StrEnum):
    EXPENSE = "expense"
    INCOME = "income"
    TRANSFER = "transfer"
    REFUND = "refund"


class ClassifiedBy(StrEnum):
    AUTO = "auto"
    USER = "user"


def check_splits_add_up(amount: Money, splits: Sequence[Money]) -> None:
    """Rule 1: at least one split, all in the movement's currency, adding up to its amount.

    Raises SplitsDoNotAddUpError (or CurrencyMismatchError for a split in another currency).
    """
    if not splits:
        raise SplitsDoNotAddUpError("a movement has at least one split")
    total = splits[0]
    for split in splits[1:]:
        total += split  # Money refuses to add different currencies
    if total.currency != amount.currency or total.amount != amount.amount:
        raise SplitsDoNotAddUpError("the splits do not add up to the movement amount")


class TransferProblem(StrEnum):
    """Why the accounts a block of splits transfers to cannot be right."""

    NOT_A_TRANSFER = "transfer_account_not_a_transfer"  # only a transfer goes to an account
    SAME_ACCOUNT = "transfer_to_same_account"
    MORE_THAN_ONE = "more_than_one_transfer_account"  # a movement links to one other half
    # The amount that arrived, only toward a manual account in another currency, opposite sign.
    BAD_TRANSFER_AMOUNT = "bad_transfer_amount"


def check_transfer_accounts(
    account_id: UUID, splits: Sequence[tuple[SplitKind | None, UUID | None]]
) -> TransferProblem | None:
    """The problem with the accounts the splits (kind, transfer account) of a movement on
    `account_id` move money to, if any. A transfer may leave its account unsaid."""
    targets = [target for _, target in splits if target is not None]
    if any(kind is not SplitKind.TRANSFER for kind, target in splits if target is not None):
        return TransferProblem.NOT_A_TRANSFER
    if account_id in targets:
        return TransferProblem.SAME_ACCOUNT
    if len(targets) > 1:
        return TransferProblem.MORE_THAN_ONE
    return None


def check_transfer_amount(
    amount: Money, transfer_amount: Decimal | None, arrives_in: str | None
) -> TransferProblem | None:
    """The problem with the amount that arrived of a transfer split of `amount`, if any.

    `arrives_in` is the currency of the manual account the split moves money to (None for any
    other split). Only there, and only when it differs from the split's own, a transfer says how
    much arrived (100 € out, 108.10 USD in), with the opposite sign. The cash half takes it.
    """
    if transfer_amount is None:
        return None  # not said yet: no half is generated, the cash does not move
    if arrives_in is None or arrives_in == amount.currency:
        return TransferProblem.BAD_TRANSFER_AMOUNT
    if transfer_amount == 0 or (transfer_amount > 0) == (amount.amount > 0):
        return TransferProblem.BAD_TRANSFER_AMOUNT
    return None
