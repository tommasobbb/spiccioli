"""API schemas: the contract with the app. Separate from the ORM models on purpose.

Amounts are strings ("-32.10"), never JSON numbers.
"""

import datetime as dt
from decimal import Decimal
from typing import Annotated, Literal
from uuid import UUID

from pydantic import BaseModel, Field

from spiccioli.domain.account import AccountType, BalanceType, ConnectionStatus, Feed
from spiccioli.domain.advances import AdvanceMode
from spiccioli.domain.categories import CategoryKind
from spiccioli.domain.consent import ConsentStatus
from spiccioli.domain.movement import (
    ClassifiedBy,
    MovementStatus,
    Origin,
    Review,
    SplitKind,
)
from spiccioli.domain.rules import RuleDirection
from spiccioli.domain.suggestions import SuggestionKind
from spiccioli.domain.sync_policy import SyncBlock, SyncOutcome
from spiccioli.services.mutations import Outcome, Rejection

_CENT = Decimal("0.01")


def amount_str(value: Decimal) -> str:
    """Two decimals when exact (-5.0000 -> "-5.00"), otherwise every significant digit."""
    if value == value.quantize(_CENT):
        return format(value.quantize(_CENT), "f")
    return format(value.normalize(), "f")


class InstitutionOut(BaseModel):
    name: str
    country: str
    logo_url: str | None


class ConnectionCreate(BaseModel):
    institution: str = Field(min_length=1, max_length=200, examples=["Fake Bank"])
    country: str = Field(default="IT", pattern=r"^[A-Za-z]{2}$")


class AuthorizationOut(BaseModel):
    connection_id: UUID
    authorization_url: str


class ConnectionOut(BaseModel):
    id: UUID
    institution: str
    country: str
    status: ConnectionStatus
    consent: ConsentStatus | None
    expires_at: dt.datetime | None
    last_synced_at: dt.datetime | None


class SyncRunOut(BaseModel):
    outcome: SyncOutcome
    block: SyncBlock | None
    date_from: dt.date | None
    new_movements: int
    updated_movements: int
    removed_movements: int
    skipped_rows: int
    error: str | None


class BalanceOut(BaseModel):
    amount: str
    currency: str
    balance_type: BalanceType
    observed_at: dt.datetime


class AccountOut(BaseModel):
    id: UUID
    connection_id: UUID | None
    key: str | None
    name: str | None
    type: AccountType
    currency: str
    balances: list[BalanceOut]


# --- device sync: GET /v1/changes ------------------------------------------------------------
# Every synced row carries `version` and `deleted_at`: devices upsert it, or remove it if deleted.


class SyncedConnection(BaseModel):
    """Public fields only: the bank session never leaves the server."""

    id: UUID
    institution: str
    country: str
    status: ConnectionStatus
    expires_at: dt.datetime | None
    last_synced_at: dt.datetime | None
    version: int
    deleted_at: dt.datetime | None


class SyncedAccount(BaseModel):
    """An account the server created on its own (cash) has a `key` and, until renamed, no
    `name`: the device translates the name from the key."""

    id: UUID
    connection_id: UUID | None
    key: str | None
    name: str | None
    type: AccountType
    feed: Feed
    currency: str
    archived_at: dt.datetime | None
    tracked: bool  # False only for cash: what I withdraw counts as spent when I withdraw it
    version: int
    deleted_at: dt.datetime | None


class SyncedBalance(BaseModel):
    id: UUID
    account_id: UUID
    amount: str
    currency: str
    balance_type: BalanceType
    observed_at: dt.datetime
    version: int
    deleted_at: dt.datetime | None


class SyncedCategory(BaseModel):
    """At most two levels. A default category has a `key` and, until renamed, no `name`:
    the device translates the name from the key."""

    id: UUID
    parent_id: UUID | None
    kind: CategoryKind
    key: str | None
    name: str | None
    position: int
    archived_at: dt.datetime | None
    symbol: str | None = Field(description="An SF Symbol name; null = the app's default look.")
    color: str | None = Field(description="A pastel's name; null = the app's default look.")
    version: int
    deleted_at: dt.datetime | None


class SyncedRule(BaseModel):
    """A classification rule. Devices run rules; the server only stores them."""

    id: UUID
    position: int = Field(description="Priority: the first matching rule wins.")
    text: str | None = Field(description="Found in the counterparty or the description.")
    account_id: UUID | None
    direction: RuleDirection
    amount_min: str | None = Field(description="On the absolute base amount.")
    amount_max: str | None
    kind: SplitKind
    category_id: UUID | None
    transfer_account_id: UUID | None = Field(description="Only for a transfer rule.")
    sure: bool = Field(description="A sure rule also marks the movement as seen.")
    version: int
    deleted_at: dt.datetime | None


class SyncedDismissedSuggestion(BaseModel):
    """A suggestion I said no to: devices must not suggest it again."""

    id: UUID
    kind: SuggestionKind
    a: UUID = Field(description="Smaller id first: a movement, or a split for a refund.")
    b: UUID
    version: int
    deleted_at: dt.datetime | None


class SyncedPerson(BaseModel):
    """Someone who owes me money or pays it back: a free name."""

    id: UUID
    name: str
    version: int
    deleted_at: dt.datetime | None


class SyncedEvent(BaseModel):
    """A trip or a project that expenses and refunds belong to. Archived, never deleted."""

    id: UUID
    name: str
    start_date: dt.date | None
    end_date: dt.date | None
    archived_at: dt.datetime | None
    version: int
    deleted_at: dt.datetime | None


class SyncedPreferences(BaseModel):
    """My settings that every device follows: one row, made by the server."""

    id: UUID
    tracking_start: dt.date | None = Field(
        description="The first payment day the app shows; null = all of them."
    )
    home_cards: list[str] | None = Field(
        description="The cards of the Home, in order; null = the app's own choice."
    )
    version: int


class SyncedDebtor(BaseModel):
    """Someone who owes me part of an advance."""

    person_id: UUID
    expected_share: str | None = Field(
        description="Only when I wrote it: zero or more, in the base currency. Left out: an "
        "equal share, computed on the device."
    )


class SyncedAdvance(BaseModel):
    """On an expense I paid for others too: what I said, never the expected amount."""

    mode: AdvanceMode
    parts: int | None = Field(description="Only for `equal_split`: how many, me included.")
    my_part: str | None = Field(description="Only for `my_part`: positive, in the base currency.")
    closed_on: dt.date | None = Field(description="Set when I closed it by hand.")
    debtors: list[SyncedDebtor] = Field(description="Who owes me, in the order I listed them.")


class SyncedAllocation(BaseModel):
    """How much of a refund split pays back an expense split."""

    expense_split_id: UUID
    amount: str = Field(description="Positive, in the base currency.")


class SyncedAccrual(BaseModel):
    """The months a split counts in, as the yearly car tax: from March, 12 months."""

    start: dt.date = Field(description="The first day of the first month.")
    months: int = Field(description="From 2 to 24.")


class SyncedSplit(BaseModel):
    id: UUID
    amount: str
    currency: str
    kind: SplitKind | None
    classified_by: ClassifiedBy
    category_id: UUID | None
    transfer_account_id: UUID | None = Field(description="Only for a transfer: the other account.")
    transfer_amount: str | None = Field(
        description="Only for a transfer to a manual account in another currency: what arrived"
        " there, in its currency, with the opposite sign."
    )
    advance: SyncedAdvance | None = Field(description="Only on an expense I paid for others too.")
    person_id: UUID | None = Field(description="Only on a refund: who sent it.")
    event_id: UUID | None = Field(description="Only on an expense or a refund: its event.")
    accrual: SyncedAccrual | None = Field(
        description="Only on an expense, an income or a refund: the months it counts in."
        " Left out: the month of its payment."
    )
    allocations: list[SyncedAllocation] = Field(
        description="Only on a refund: the expenses it pays back."
    )


class SyncedMerge(BaseModel):
    """On a movement another one was merged into: which one, and what I had typed."""

    merged_id: UUID
    date: dt.date
    amount: str
    counterparty: str | None
    description: str


class SyncedMovement(BaseModel):
    """A movement with all its live splits: they sync as one block (data model, rule 1)."""

    id: UUID
    account_id: UUID
    source_record_id: UUID | None
    date: dt.date
    booking_date: dt.date | None
    amount: str
    currency: str
    original_amount: str | None
    original_currency: str | None
    base_amount: str
    base_currency: str = Field(description="The user's base currency, for `base_amount`.")
    counterparty: str | None
    description: str
    title: str | None
    status: MovementStatus
    origin: Origin
    review: Review
    merged_into: UUID | None
    merge: SyncedMerge | None = Field(
        default=None, description="Set on a survivor: what to separate it from (unmerge)."
    )
    transfer_with: UUID | None
    created_at: dt.datetime
    splits: list[SyncedSplit]
    splits_version: int = Field(description="Send it back as `base_splits_version`.")
    version: int
    deleted_at: dt.datetime | None


class ChangesOut(BaseModel):
    until: int = Field(description="Pass it back as `since` on the next call.")
    has_more: bool = Field(description="Call again right away with `since=until`.")
    connections: list[SyncedConnection]
    accounts: list[SyncedAccount]
    balances: list[SyncedBalance]
    categories: list[SyncedCategory]
    people: list[SyncedPerson]
    events: list[SyncedEvent]
    rules: list[SyncedRule]
    dismissed_suggestions: list[SyncedDismissedSuggestion]
    preferences: SyncedPreferences | None = Field(
        default=None, description="Only on the page where they changed."
    )
    movements: list[SyncedMovement]


# --- device sync: POST /v1/changes -----------------------------------------------------------
# Every mutation sets a value, so a batch sent twice does no harm. Results come in the same order.
# Nullable fields default to None: the Swift client leaves out keys whose value is nil.

AmountIn = Annotated[str, Field(pattern=r"^-?\d{1,15}(\.\d{1,4})?$", examples=["-32.10"])]


class SetTitleIn(BaseModel):
    type: Literal["set_title"]
    id: UUID
    movement_id: UUID
    title: str | None = Field(default=None, max_length=200)  # left out = no title


class SetReviewIn(BaseModel):
    type: Literal["set_review"]
    id: UUID
    movement_id: UUID
    review: Review


class DebtorIn(BaseModel):
    person_id: UUID
    expected_share: AmountIn | None = None  # left out: an equal share, computed on the device


class AdvanceIn(BaseModel):
    mode: AdvanceMode
    parts: int | None = Field(default=None, ge=2, le=1000)  # only for equal_split
    my_part: AmountIn | None = None  # only for my_part: positive, in the base currency
    closed_on: dt.date | None = None  # set when I close it by hand
    debtors: list[DebtorIn] = Field(default_factory=list, max_length=100)  # who owes me


class AllocationIn(BaseModel):
    expense_split_id: UUID
    amount: AmountIn  # positive, in the base currency


class AccrualIn(BaseModel):
    start: dt.date  # the first day of the first month
    months: int  # from 2 to 24


class SplitIn(BaseModel):
    id: UUID
    amount: AmountIn
    kind: SplitKind | None = None  # left out = not classified yet
    classified_by: ClassifiedBy
    category_id: UUID | None = None
    transfer_account_id: UUID | None = None  # only for a transfer: the other account
    # Only for a transfer to a manual account in another currency: what arrived, opposite sign.
    transfer_amount: AmountIn | None = None
    advance: AdvanceIn | None = None  # only on an expense I paid for others too
    # Only on a refund: the expenses it pays back. Left out = none.
    allocations: list[AllocationIn] = Field(default_factory=list, max_length=100)
    person_id: UUID | None = None  # only on a refund: who sent it
    event_id: UUID | None = None  # only on an expense or a refund: the event it belongs to
    accrual: AccrualIn | None = None  # only on an expense, income or refund; left out = no accrual


class ReplaceSplitsIn(BaseModel):
    """The whole block: splits left out are removed. In the movement's currency."""

    type: Literal["replace_splits"]
    id: UUID
    movement_id: UUID
    base_splits_version: int
    splits: list[SplitIn] = Field(min_length=1, max_length=100)


class UpsertPersonIn(BaseModel):
    """A person, new or renamed. Last writer wins."""

    type: Literal["upsert_person"]
    id: UUID
    person_id: UUID
    name: str = Field(max_length=100)


class UpsertEventIn(BaseModel):
    """The whole event, new or changed. Last writer wins. Archived ones stay on their splits."""

    type: Literal["upsert_event"]
    id: UUID
    event_id: UUID
    name: str = Field(max_length=100)
    start_date: dt.date | None = None  # left out = no date
    end_date: dt.date | None = None
    archived: bool


class UpsertCategoryIn(BaseModel):
    """The whole category, new or changed. Last writer wins."""

    type: Literal["upsert_category"]
    id: UUID
    category_id: UUID
    parent_id: UUID | None = None  # left out = top level
    kind: CategoryKind
    name: str | None = Field(default=None, max_length=100)  # left out: only for default ones
    position: int = Field(ge=0)
    archived: bool
    # Left out = the app's default look. A value a device does not know falls back to it too.
    symbol: str | None = Field(default=None, pattern=r"^[a-z0-9.]{1,64}$", examples=["cart"])
    color: str | None = Field(default=None, pattern=r"^[a-z]{1,16}$", examples=["mint"])


PositiveAmountIn = Annotated[str, Field(pattern=r"^\d{1,15}(\.\d{1,4})?$", examples=["3.00"])]


class UpsertRuleIn(BaseModel):
    """The whole rule, new or changed. Last writer wins. At least one condition."""

    type: Literal["upsert_rule"]
    id: UUID
    rule_id: UUID
    position: int = Field(ge=0)
    text: str | None = Field(default=None, max_length=200)
    account_id: UUID | None = None
    direction: RuleDirection
    amount_min: PositiveAmountIn | None = None
    amount_max: PositiveAmountIn | None = None
    kind: SplitKind
    category_id: UUID | None = None
    transfer_account_id: UUID | None = None  # only for a transfer rule
    sure: bool


class DeleteEventIn(BaseModel):
    """The event goes away; the splits that had it are left without one."""

    type: Literal["delete_event"]
    id: UUID
    event_id: UUID


class DeleteRuleIn(BaseModel):
    type: Literal["delete_rule"]
    id: UUID
    rule_id: UUID


class UpsertAccountIn(BaseModel):
    """A manual account, new or changed. Last writer wins; the type and the currency are fixed
    once created."""

    type: Literal["upsert_account"]
    id: UUID
    account_id: UUID
    name: str | None = Field(default=None, max_length=200)  # left out: only for default ones
    account_type: AccountType
    archived: bool
    tracked: bool = True  # False only for cash (`untracked_not_cash` otherwise)
    # Left out: the base currency for a new account. One without ECB rates is
    # `unsupported_currency`; a different one on an existing account is `currency_changed`.
    currency: str | None = Field(default=None, pattern=r"^[A-Z]{3}$")


class RenameAccountIn(BaseModel):
    """The name of any account, bank and Satispay ones too. Last writer wins; a reconnect
    never overwrites it."""

    type: Literal["rename_account"]
    id: UUID
    account_id: UUID
    name: str | None = Field(default=None, max_length=200)  # left out or blank = the default


class UpsertManualMovementIn(BaseModel):
    """A movement I typed, new or changed, with its whole split block (in the account's
    currency). Refused once a source row has replaced its facts."""

    type: Literal["upsert_manual_movement"]
    id: UUID
    movement_id: UUID
    account_id: UUID
    date: dt.date
    amount: AmountIn
    counterparty: str | None = Field(default=None, max_length=200)
    description: str = Field(default="", max_length=500)
    base_splits_version: int = Field(ge=0, description="0 for a new movement.")
    splits: list[SplitIn] = Field(min_length=1, max_length=100)


class UpsertGeneratedMovementIn(BaseModel):
    """The other half of a transfer to a manual account or a bank-fed wallet (PayPal), generated
    on the device from the transfer split of `transfer_with` (opposite amount, transfer back to
    its account)."""

    type: Literal["upsert_generated_movement"]
    id: UUID
    movement_id: UUID
    transfer_with: UUID
    account_id: UUID
    date: dt.date
    amount: AmountIn
    counterparty: str | None = Field(default=None, max_length=200)
    description: str = Field(default="", max_length=500)
    base_splits_version: int = Field(ge=0, description="0 for a new movement.")
    splits: list[SplitIn] = Field(min_length=1, max_length=100)


class DeleteMovementIn(BaseModel):
    """Only a movement I typed and not reconciled yet, or a generated half."""

    type: Literal["delete_movement"]
    id: UUID
    movement_id: UUID


class AddBalanceSnapshotIn(BaseModel):
    """A balance counted on a manual account."""

    type: Literal["add_balance_snapshot"]
    id: UUID
    snapshot_id: UUID
    account_id: UUID
    amount: AmountIn
    observed_at: dt.datetime


class MergeMovementsIn(BaseModel):
    """The same payment in two movements: a typed one and one from a source, same account.
    The survivor is the one with the smaller id."""

    type: Literal["merge_movements"]
    id: UUID
    survivor_id: UUID
    merged_id: UUID


class UnmergeMovementsIn(BaseModel):
    """Separate two merged movements. The server puts the facts back; each gets its whole split
    block (in the account's currency): the survivor's built on `base_splits_version`."""

    type: Literal["unmerge_movements"]
    id: UUID
    survivor_id: UUID
    merged_id: UUID
    base_splits_version: int
    survivor_splits: list[SplitIn] = Field(min_length=1, max_length=100)
    merged_splits: list[SplitIn] = Field(min_length=1, max_length=100)


class DismissSuggestionIn(BaseModel):
    """I said no to a suggestion. `suggestion_id` comes from the pair, so every device sends the
    same row."""

    type: Literal["dismiss_suggestion"]
    id: UUID
    suggestion_id: UUID
    kind: SuggestionKind
    a: UUID = Field(description="Smaller id first.")
    b: UUID


class LinkTransferIn(BaseModel):
    """Two movements from sources are the halves of one transfer: they point to each other.
    Their transfer splits come as `replace_splits`."""

    type: Literal["link_transfer"]
    id: UUID
    a: UUID
    b: UUID


class UnlinkTransferIn(BaseModel):
    """Two halves linked by mistake stop pointing to each other. Their splits come as
    `replace_splits`, the "no" to the pair as `dismiss_suggestion`."""

    type: Literal["unlink_transfer"]
    id: UUID
    a: UUID
    b: UUID


class SetTrackingStartIn(BaseModel):
    """The first payment day the app shows, on every device. Last writer wins."""

    type: Literal["set_tracking_start"]
    id: UUID
    tracking_start: dt.date | None = None  # left out = all of them


class SetHomeCardsIn(BaseModel):
    """The cards of the Home, in order, on every device. Last writer wins. Plain texts, not an
    enum: an older app skips a card it does not know instead of failing the sync."""

    type: Literal["set_home_cards"]
    id: UUID
    home_cards: list[Annotated[str, Field(min_length=1, max_length=80)]] | None = Field(
        default=None, max_length=30
    )  # left out = the app's own choice


MutationIn = Annotated[
    SetTitleIn
    | SetReviewIn
    | ReplaceSplitsIn
    | UpsertCategoryIn
    | UpsertPersonIn
    | UpsertEventIn
    | DeleteEventIn
    | UpsertRuleIn
    | DeleteRuleIn
    | UpsertAccountIn
    | RenameAccountIn
    | UpsertManualMovementIn
    | UpsertGeneratedMovementIn
    | DeleteMovementIn
    | AddBalanceSnapshotIn
    | MergeMovementsIn
    | UnmergeMovementsIn
    | DismissSuggestionIn
    | LinkTransferIn
    | UnlinkTransferIn
    | SetTrackingStartIn
    | SetHomeCardsIn,
    Field(discriminator="type"),
]


class PushIn(BaseModel):
    mutations: list[MutationIn] = Field(max_length=500)


class MutationResultOut(BaseModel):
    id: UUID
    outcome: Outcome
    rejection: Rejection | None
    splits_version: int | None


class PushOut(BaseModel):
    results: list[MutationResultOut]


class ImportOut(BaseModel):
    """What an imported file changed, in movements; `skipped` counts rows that were not read."""

    new: int
    updated: int
    removed: int
    skipped: int


class MeOut(BaseModel):
    """Who the token belongs to. The app keeps `user_id` next to its local copy of the data: a
    different user (another server, a database made again) means that copy must be dropped."""

    user_id: UUID
    device: str
