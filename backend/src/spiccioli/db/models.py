"""ORM models. Every model lives here, so Alembic autogenerate sees all of them.

Names and meaning follow the data model on Notion (Modello dati). Money is
numeric(19, 4) plus an ISO currency code; payment and booking dates are DATE.
"""

import datetime as dt
from decimal import Decimal
from typing import Any
from uuid import UUID

from sqlalchemy import (
    BigInteger,
    Boolean,
    CheckConstraint,
    Date,
    DateTime,
    ForeignKey,
    Index,
    Integer,
    Numeric,
    String,
    Text,
    UniqueConstraint,
    Uuid,
    func,
    text,
)
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import Mapped, mapped_column, relationship

from spiccioli.db.base import Base, OwnedMixin, SyncedMixin, TimestampedMixin, enum_column
from spiccioli.domain.account import AccountType, BalanceType, ConnectionStatus, Feed
from spiccioli.domain.advances import AdvanceMode
from spiccioli.domain.bank_row import RowStatus
from spiccioli.domain.categories import CategoryKind
from spiccioli.domain.movement import ClassifiedBy, MovementStatus, Origin, Review, SplitKind
from spiccioli.domain.rules import RuleDirection
from spiccioli.domain.suggestions import SuggestionKind
from spiccioli.domain.sync_policy import SyncBlock, SyncOutcome, SyncTrigger

AMOUNT = Numeric(19, 4)
CURRENCY = String(3)


class User(TimestampedMixin, Base):
    __tablename__ = "users"

    base_currency: Mapped[str] = mapped_column(CURRENCY, default="EUR")
    # Last version handed out to this user's synced rows (db/versioning.py). Never decreases.
    change_seq: Mapped[int] = mapped_column(BigInteger, default=0, server_default="0")


class DeviceToken(TimestampedMixin, Base):
    """A device's key to the API (one for the iPhone, one for the Mac...), made with
    `spiccioli token create`. Only its SHA-256 is stored: the token itself is shown once and then
    lives in the device's Keychain. Revoking a token deletes the row. Never synced."""

    __tablename__ = "device_tokens"

    user_id: Mapped[UUID] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    device: Mapped[str] = mapped_column(String(100))
    token_hash: Mapped[str] = mapped_column(String(64), unique=True)

    user: Mapped[User] = relationship()


class Connection(SyncedMixin, Base):
    """The permission given to a bank through a provider (collegamento)."""

    __tablename__ = "connections"
    __table_args__ = (Index("ix_connections_user_id_version", "user_id", "version"),)

    provider: Mapped[str] = mapped_column(String(32))
    institution: Mapped[str] = mapped_column(String(200))
    country: Mapped[str] = mapped_column(String(2))
    status: Mapped[ConnectionStatus] = mapped_column(
        enum_column(ConnectionStatus, "connection_status")
    )
    auth_state: Mapped[str | None] = mapped_column(String(64), unique=True)
    encrypted_session: Mapped[str | None] = mapped_column(Text)
    expires_at: Mapped[dt.datetime | None] = mapped_column(DateTime(timezone=True))
    last_synced_at: Mapped[dt.datetime | None] = mapped_column(DateTime(timezone=True))
    cutoff_date: Mapped[dt.date | None] = mapped_column(Date)  # import from here on

    accounts: Mapped[list[Account]] = relationship(back_populates="connection")


class Account(SyncedMixin, Base):
    __tablename__ = "accounts"
    __table_args__ = (
        Index("ix_accounts_user_id_version", "user_id", "version"),
        Index(
            "uq_accounts_user_id_identification_hash",
            "user_id",
            "identification_hash",
            unique=True,
            postgresql_where=text("identification_hash IS NOT NULL"),
        ),
        Index(
            "uq_accounts_user_id_key",
            "user_id",
            "key",
            unique=True,
            postgresql_where=text("key IS NOT NULL"),
        ),
    )

    connection_id: Mapped[UUID | None] = mapped_column(ForeignKey("connections.id"), index=True)
    # Stable across renewals. Provider ids are opaque, with no documented length: always Text.
    identification_hash: Mapped[str | None] = mapped_column(Text)
    provider_uid: Mapped[str | None] = mapped_column(String(128))  # changes at every renewal
    # Accounts the server creates (cash, Satispay...) have a fixed key and no name until the
    # user renames them: devices translate the name from the key, like default categories.
    key: Mapped[str | None] = mapped_column(String(64))
    name: Mapped[str | None] = mapped_column(String(200))
    type: Mapped[AccountType] = mapped_column(enum_column(AccountType, "account_type"))
    feed: Mapped[Feed] = mapped_column(enum_column(Feed, "account_feed"))
    currency: Mapped[str] = mapped_column(CURRENCY)
    archived_at: Mapped[dt.datetime | None] = mapped_column(DateTime(timezone=True))
    # Only cash can be untracked: what I withdraw counts as spent when I withdraw it.
    tracked: Mapped[bool] = mapped_column(Boolean, default=True, server_default=text("true"))

    connection: Mapped[Connection | None] = relationship(back_populates="accounts")


class BalanceSnapshot(SyncedMixin, Base):
    __tablename__ = "balance_snapshots"
    __table_args__ = (Index("ix_balance_snapshots_user_id_version", "user_id", "version"),)

    account_id: Mapped[UUID] = mapped_column(ForeignKey("accounts.id"), index=True)
    amount: Mapped[Decimal] = mapped_column(AMOUNT)
    currency: Mapped[str] = mapped_column(CURRENCY)
    balance_type: Mapped[BalanceType] = mapped_column(enum_column(BalanceType, "balance_type"))
    observed_at: Mapped[dt.datetime] = mapped_column(DateTime(timezone=True))


class SourceRecord(OwnedMixin, Base):
    """A row exactly as the source sent it. Stays on the server."""

    __tablename__ = "source_records"
    __table_args__ = (
        Index("uq_source_records_account_id_fingerprint", "account_id", "fingerprint", unique=True),
        Index(
            "uq_source_records_account_id_entry_reference",
            "account_id",
            "entry_reference",
            unique=True,
            postgresql_where=text("entry_reference IS NOT NULL"),
        ),
    )

    account_id: Mapped[UUID] = mapped_column(ForeignKey("accounts.id"))
    raw: Mapped[dict[str, Any]] = mapped_column(JSONB)
    entry_reference: Mapped[str | None] = mapped_column(Text)
    fingerprint: Mapped[str] = mapped_column(String(64))
    status: Mapped[RowStatus] = mapped_column(enum_column(RowStatus, "source_record_status"))
    first_seen_at: Mapped[dt.datetime] = mapped_column(DateTime(timezone=True))
    last_seen_at: Mapped[dt.datetime] = mapped_column(DateTime(timezone=True))


class Movement(SyncedMixin, Base):
    """The fact on the account. Facts from the source are never edited by the user."""

    __tablename__ = "movements"
    __table_args__ = (
        Index("ix_movements_account_id_status", "account_id", "status"),
        Index("ix_movements_user_id_date", "user_id", "date"),
        Index("ix_movements_user_id_version", "user_id", "version"),
    )

    account_id: Mapped[UUID] = mapped_column(ForeignKey("accounts.id"))
    source_record_id: Mapped[UUID | None] = mapped_column(
        ForeignKey("source_records.id"), index=True
    )
    date: Mapped[dt.date] = mapped_column(Date)  # when I paid
    booking_date: Mapped[dt.date | None] = mapped_column(Date)
    amount: Mapped[Decimal] = mapped_column(AMOUNT)  # in the account currency, signed
    currency: Mapped[str] = mapped_column(CURRENCY)
    original_amount: Mapped[Decimal | None] = mapped_column(AMOUNT)
    original_currency: Mapped[str | None] = mapped_column(CURRENCY)
    base_amount: Mapped[Decimal] = mapped_column(AMOUNT)  # in the user's base currency
    counterparty: Mapped[str | None] = mapped_column(String(200))
    description: Mapped[str] = mapped_column(Text)
    title: Mapped[str | None] = mapped_column(String(200))  # the only field the user writes
    status: Mapped[MovementStatus] = mapped_column(enum_column(MovementStatus, "movement_status"))
    origin: Mapped[Origin] = mapped_column(enum_column(Origin, "movement_origin"))
    review: Mapped[Review] = mapped_column(enum_column(Review, "movement_review"))
    merged_into: Mapped[UUID | None] = mapped_column(ForeignKey("movements.id"))
    transfer_with: Mapped[UUID | None] = mapped_column(ForeignKey("movements.id"))
    # The facts I typed, kept when a source row replaced them (reconciliation), to split again.
    manual_facts: Mapped[dict[str, Any] | None] = mapped_column(JSONB)

    splits: Mapped[list[Split]] = relationship(back_populates="movement")


class Category(SyncedMixin, Base):
    """A category of expenses or of income, at most two levels deep (domain/categories.py).

    Default ones carry a fixed `key` and no `name`: devices translate the name from the key
    until the user renames them. Categories are archived, never deleted: splits keep them.
    """

    __tablename__ = "categories"
    __table_args__ = (
        Index("ix_categories_user_id_version", "user_id", "version"),
        Index(
            "uq_categories_user_id_key",
            "user_id",
            "key",
            unique=True,
            postgresql_where=text("key IS NOT NULL"),
        ),
    )

    parent_id: Mapped[UUID | None] = mapped_column(ForeignKey("categories.id"), index=True)
    kind: Mapped[CategoryKind] = mapped_column(enum_column(CategoryKind, "category_kind"))
    key: Mapped[str | None] = mapped_column(String(64))
    name: Mapped[str | None] = mapped_column(String(100))
    position: Mapped[int] = mapped_column(Integer)  # order among siblings
    archived_at: Mapped[dt.datetime | None] = mapped_column(DateTime(timezone=True))
    # How it looks, chosen by the user: an SF Symbol name and a pastel's name. Null = the app's
    # default look. Appearance only: the server stores them, devices decide what they mean.
    symbol: Mapped[str | None] = mapped_column(String(64))
    color: Mapped[str | None] = mapped_column(String(16))


class Person(SyncedMixin, Base):
    """Someone who owes me money or pays it back: a free name, no address book. The device
    creates it; two people may share a name. Last writer wins on the name."""

    __tablename__ = "people"
    __table_args__ = (Index("ix_people_user_id_version", "user_id", "version"),)

    name: Mapped[str] = mapped_column(String(100))


class Event(SyncedMixin, Base):
    """A trip or a project (Amsterdam, the new kitchen) that pieces of spending belong to.
    The device creates it; the dates are optional and only shown. An archived event stays on
    the splits that have it; deleting one takes it off them all (`delete_event`)."""

    __tablename__ = "events"
    __table_args__ = (
        Index("ix_events_user_id_version", "user_id", "version"),
        CheckConstraint(
            "start_date IS NULL OR end_date IS NULL OR end_date >= start_date",
            name="dates_in_order",
        ),
    )

    name: Mapped[str] = mapped_column(String(100))
    start_date: Mapped[dt.date | None] = mapped_column(Date)
    end_date: Mapped[dt.date | None] = mapped_column(Date)
    archived_at: Mapped[dt.datetime | None] = mapped_column(DateTime(timezone=True))


class Split(SyncedMixin, Base):
    """What a piece of a movement means to me.

    An expense I paid for others too carries an advance (domain/advances.py): the four
    `advance_*` columns, all null without one, and who owes me (`debtors`). A refund may say
    who sent it (`person_id`). An expense or a refund may belong to an event (`event_id`):
    its total counts my share.
    """

    __tablename__ = "splits"
    __table_args__ = (
        Index("ix_splits_user_id_version", "user_id", "version"),
        CheckConstraint("advance_mode IS NULL OR kind = 'expense'", name="advance_only_on_expense"),
        CheckConstraint(
            "(advance_parts IS NULL) = (advance_mode IS DISTINCT FROM 'equal_split')"
            " AND (advance_parts IS NULL OR advance_parts >= 2)",
            name="advance_parts_with_equal_split",
        ),
        CheckConstraint(
            "(advance_my_part IS NULL) = (advance_mode IS DISTINCT FROM 'my_part')"
            " AND (advance_my_part IS NULL OR advance_my_part >= 0)",
            name="advance_my_part_with_my_part",
        ),
        CheckConstraint(
            "advance_closed_on IS NULL OR advance_mode IS NOT NULL",
            name="advance_closed_on_with_advance",
        ),
        CheckConstraint("person_id IS NULL OR kind = 'refund'", name="person_only_on_refund"),
        CheckConstraint(
            "event_id IS NULL OR kind IN ('expense', 'refund')",
            name="event_only_on_expense_or_refund",
        ),
        CheckConstraint(
            "transfer_amount IS NULL OR (kind = 'transfer' AND transfer_account_id IS NOT NULL)",
            name="transfer_amount_only_on_transfer",
        ),
        CheckConstraint(
            "(accrual_start IS NULL) = (accrual_months IS NULL)"
            " AND (accrual_start IS NULL OR (kind IN ('expense', 'income', 'refund')"
            " AND EXTRACT(DAY FROM accrual_start) = 1 AND accrual_months BETWEEN 2 AND 24))",
            name="accrual_on_expense_income_or_refund",
        ),
    )

    movement_id: Mapped[UUID] = mapped_column(ForeignKey("movements.id"), index=True)
    amount: Mapped[Decimal] = mapped_column(AMOUNT)
    currency: Mapped[str] = mapped_column(CURRENCY)
    kind: Mapped[SplitKind | None] = mapped_column(enum_column(SplitKind, "split_kind"))
    classified_by: Mapped[ClassifiedBy] = mapped_column(
        enum_column(ClassifiedBy, "split_classified_by")
    )
    category_id: Mapped[UUID | None] = mapped_column(ForeignKey("categories.id"), index=True)
    # A transfer's other account. Toward a manual account the Core generates the other half.
    transfer_account_id: Mapped[UUID | None] = mapped_column(ForeignKey("accounts.id"))
    # What arrived there, in that manual account's currency when it differs (opposite sign).
    transfer_amount: Mapped[Decimal | None] = mapped_column(AMOUNT)
    advance_mode: Mapped[AdvanceMode | None] = mapped_column(
        enum_column(AdvanceMode, "advance_mode")
    )
    advance_parts: Mapped[int | None] = mapped_column(Integer)  # only "divided by N"
    advance_my_part: Mapped[Decimal | None] = mapped_column(AMOUNT)  # base currency, positive
    advance_closed_on: Mapped[dt.date | None] = mapped_column(Date)  # closed by hand
    person_id: Mapped[UUID | None] = mapped_column(ForeignKey("people.id"), index=True)  # refunds
    event_id: Mapped[UUID | None] = mapped_column(ForeignKey("events.id"), index=True)
    # Accrual (domain/accrual.py): the months it counts in, both null = the month of payment.
    accrual_start: Mapped[dt.date | None] = mapped_column(Date)  # the first of a month
    accrual_months: Mapped[int | None] = mapped_column(Integer)

    movement: Mapped[Movement] = relationship(back_populates="splits")
    # On a refund: the expenses it pays back. Deleted ones too (filter on `deleted_at`).
    allocations: Mapped[list[RefundAllocation]] = relationship(
        back_populates="refund_split", foreign_keys="RefundAllocation.refund_split_id"
    )
    # On an expense with an advance: who owes me. Deleted ones too (filter on `deleted_at`).
    debtors: Mapped[list[AdvanceDebtor]] = relationship(back_populates="split")


class RefundAllocation(SyncedMixin, Base):
    """How much of a refund split pays back an expense split (abbinamento), in the base
    currency. It travels inside its refund split, so writing one changes that split's block.
    One row per pair: matched again after being removed, the same row comes back."""

    __tablename__ = "refund_allocations"
    __table_args__ = (
        Index("ix_refund_allocations_user_id_version", "user_id", "version"),
        UniqueConstraint("refund_split_id", "expense_split_id", name="uq_refund_allocations_pair"),
        CheckConstraint("amount > 0", name="amount_positive"),
    )

    refund_split_id: Mapped[UUID] = mapped_column(ForeignKey("splits.id"), index=True)
    expense_split_id: Mapped[UUID] = mapped_column(ForeignKey("splits.id"), index=True)
    amount: Mapped[Decimal] = mapped_column(AMOUNT)
    currency: Mapped[str] = mapped_column(CURRENCY)  # the user's base currency

    refund_split: Mapped[Split] = relationship(
        back_populates="allocations", foreign_keys=[refund_split_id]
    )


class AdvanceDebtor(SyncedMixin, Base):
    """Someone who owes me part of an expense's advance, with the part I wrote (base currency),
    or none: then the device computes an equal share. It travels inside its split, so writing
    one changes that split's block. One row per pair: listed again after being removed, the
    same row comes back."""

    __tablename__ = "advance_debtors"
    __table_args__ = (
        Index("ix_advance_debtors_user_id_version", "user_id", "version"),
        UniqueConstraint("split_id", "person_id", name="uq_advance_debtors_pair"),
        CheckConstraint(
            "expected_share IS NULL OR expected_share >= 0", name="expected_share_not_negative"
        ),
    )

    split_id: Mapped[UUID] = mapped_column(ForeignKey("splits.id"), index=True)
    person_id: Mapped[UUID] = mapped_column(ForeignKey("people.id"), index=True)
    position: Mapped[int] = mapped_column(Integer)  # the order I listed them in
    expected_share: Mapped[Decimal | None] = mapped_column(AMOUNT)

    split: Mapped[Split] = relationship(back_populates="debtors")


class Rule(SyncedMixin, Base):
    """ "If a movement looks like this, it means that". Stored and synced here, run on the device.

    Conditions are all optional but at least one is set (domain/rules.py): text found in the
    counterparty or description, an account, a sign, a range on the absolute base amount.
    """

    __tablename__ = "rules"
    __table_args__ = (Index("ix_rules_user_id_version", "user_id", "version"),)

    position: Mapped[int] = mapped_column(Integer)  # priority: the first matching rule wins
    text: Mapped[str | None] = mapped_column(String(200))
    account_id: Mapped[UUID | None] = mapped_column(ForeignKey("accounts.id"))
    direction: Mapped[RuleDirection] = mapped_column(enum_column(RuleDirection, "rule_direction"))
    amount_min: Mapped[Decimal | None] = mapped_column(AMOUNT)  # in the base currency
    amount_max: Mapped[Decimal | None] = mapped_column(AMOUNT)
    kind: Mapped[SplitKind] = mapped_column(enum_column(SplitKind, "rule_kind"))
    category_id: Mapped[UUID | None] = mapped_column(ForeignKey("categories.id"))
    transfer_account_id: Mapped[UUID | None] = mapped_column(ForeignKey("accounts.id"))
    sure: Mapped[bool] = mapped_column(Boolean)  # a sure rule also marks the movement as seen


class Preferences(SyncedMixin, Base):
    """My settings that every device follows, one row per user, made by the server the first
    time a device sets one. Each field changes through its own mutation (last writer wins), so
    a device that sets one never overwrites another.

    `tracking_start`: the first payment day the app shows (None = all of them). Meaning, not a
    fact: the server only keeps it to sync it; older movements stay here and on the devices.

    `home_cards`: the cards of the Home in order, as the app writes them (None = the app's own
    choice). Opaque here: what each one is, the app knows.
    """

    __tablename__ = "preferences"
    __table_args__ = (
        Index("ix_preferences_user_id_version", "user_id", "version"),
        UniqueConstraint("user_id", name="uq_preferences_user"),
    )

    tracking_start: Mapped[dt.date | None] = mapped_column(Date)
    home_cards: Mapped[list[str] | None] = mapped_column(JSONB(none_as_null=True))


class DismissedSuggestion(SyncedMixin, Base):
    """A suggestion I said no to (rule 7): kept so it never comes back, on any device.

    `a` and `b` are the two things the app wanted to link (movements, splits for a refund, a
    movement and an event), smaller id first: no foreign key, since they may be any of these.
    """

    __tablename__ = "dismissed_suggestions"
    __table_args__ = (
        Index("ix_dismissed_suggestions_user_id_version", "user_id", "version"),
        UniqueConstraint("user_id", "kind", "a", "b", name="uq_dismissed_suggestions_pair"),
    )

    kind: Mapped[SuggestionKind] = mapped_column(enum_column(SuggestionKind, "suggestion_kind"))
    a: Mapped[UUID] = mapped_column(Uuid)
    b: Mapped[UUID] = mapped_column(Uuid)


class SyncRun(OwnedMixin, Base):
    """Every sync attempt, run or blocked. Fetches without the user present count toward the
    daily bank limit."""

    __tablename__ = "sync_runs"
    __table_args__ = (
        Index("ix_sync_runs_connection_id_started_at", "connection_id", "started_at"),
    )

    connection_id: Mapped[UUID] = mapped_column(ForeignKey("connections.id"))
    trigger: Mapped[SyncTrigger] = mapped_column(enum_column(SyncTrigger, "sync_trigger"))
    outcome: Mapped[SyncOutcome] = mapped_column(enum_column(SyncOutcome, "sync_outcome"))
    block: Mapped[SyncBlock | None] = mapped_column(enum_column(SyncBlock, "sync_block"))
    fetched: Mapped[bool]  # did it call the bank? only these count toward the limit
    # did the bank accept the headers saying the user is present? those fetches don't count
    psu_present: Mapped[bool] = mapped_column(Boolean, default=False, server_default=text("false"))
    error: Mapped[str | None] = mapped_column(String(200))  # never contains bank data
    date_from: Mapped[dt.date | None] = mapped_column(Date)
    new_movements: Mapped[int] = mapped_column(Integer, default=0)
    updated_movements: Mapped[int] = mapped_column(Integer, default=0)
    removed_movements: Mapped[int] = mapped_column(Integer, default=0)
    skipped_rows: Mapped[int] = mapped_column(Integer, default=0)
    started_at: Mapped[dt.datetime] = mapped_column(DateTime(timezone=True))
    finished_at: Mapped[dt.datetime | None] = mapped_column(DateTime(timezone=True))


class ExchangeRate(Base):
    """An ECB reference rate: how many units of `currency` one euro bought on `date`.
    A fact, the same for every user: no owner, never synced to the devices."""

    __tablename__ = "exchange_rates"

    date: Mapped[dt.date] = mapped_column(Date, primary_key=True)
    currency: Mapped[str] = mapped_column(CURRENCY, primary_key=True)
    per_eur: Mapped[Decimal] = mapped_column(Numeric(19, 6))
    created_at: Mapped[dt.datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now()
    )
