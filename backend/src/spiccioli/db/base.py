"""Declarative base and the columns every synced table shares."""

import datetime as dt
from enum import StrEnum
from uuid import UUID, uuid7

from sqlalchemy import BigInteger, DateTime, Enum, ForeignKey, MetaData, func
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column

# Deterministic constraint names, so Alembic migrations can find and alter them later.
NAMING_CONVENTION = {
    "ix": "ix_%(column_0_label)s",
    "uq": "uq_%(table_name)s_%(column_0_name)s",
    "ck": "ck_%(table_name)s_%(constraint_name)s",
    "fk": "fk_%(table_name)s_%(column_0_name)s_%(referred_table_name)s",
    "pk": "pk_%(table_name)s",
}


class Base(DeclarativeBase):
    metadata = MetaData(naming_convention=NAMING_CONVENTION)


class TimestampedMixin:
    id: Mapped[UUID] = mapped_column(primary_key=True, default=uuid7)
    created_at: Mapped[dt.datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now()
    )
    updated_at: Mapped[dt.datetime] = mapped_column(
        DateTime(timezone=True), server_default=func.now(), onupdate=func.now()
    )


class OwnedMixin(TimestampedMixin):
    """Every row a user owns: owner, timestamps and soft delete (data model, 'Ogni riga...')."""

    user_id: Mapped[UUID] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    deleted_at: Mapped[dt.datetime | None] = mapped_column(DateTime(timezone=True))


class SyncedMixin(OwnedMixin):
    """A row that reaches the devices. `version` is the user's change counter at the last write,
    stamped by `db/versioning.py`: devices ask for "changes after version X", never after a time.
    Each model indexes (user_id, version) in its own __table_args__."""

    version: Mapped[int] = mapped_column(BigInteger)


def enum_column[E: StrEnum](enum: type[E], name: str) -> Enum:
    """Store a StrEnum as its value in a VARCHAR with a CHECK constraint (no Postgres ENUM type,
    so adding a value is a plain migration)."""
    return Enum(
        enum,
        name=name,
        native_enum=False,
        create_constraint=True,
        length=32,
        values_callable=lambda members: [member.value for member in members],
    )
