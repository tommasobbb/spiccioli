"""API schemas: the contract with the app. Separate from the ORM models on purpose.

Amounts are strings ("-32.10"), never JSON numbers.
"""

import datetime as dt
from decimal import Decimal
from uuid import UUID

from pydantic import BaseModel, Field

from spiccioli.domain.account import AccountType, BalanceType, ConnectionStatus
from spiccioli.domain.consent import ConsentStatus
from spiccioli.domain.movement import MovementStatus, Review
from spiccioli.domain.sync_policy import SyncBlock, SyncOutcome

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
    name: str
    type: AccountType
    currency: str
    balances: list[BalanceOut]


class MovementOut(BaseModel):
    id: UUID
    account_id: UUID
    date: dt.date
    booking_date: dt.date | None
    amount: str
    currency: str
    counterparty: str | None
    description: str
    title: str | None
    status: MovementStatus
    review: Review


class MovementPage(BaseModel):
    items: list[MovementOut]
    next_cursor: str | None
