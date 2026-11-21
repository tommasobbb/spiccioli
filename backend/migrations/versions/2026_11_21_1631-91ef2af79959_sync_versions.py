"""sync versions: users.change_seq and a version on every synced table

Rows that already exist get version 1 and their owner's counter starts at 1, so a device
asking for changes since 0 receives them.

Revision ID: 91ef2af79959
Revises: 670d8e1ac79f
Create Date: 2026-11-21 16:31:41.633919

"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

# revision identifiers, used by Alembic.
revision: str = "91ef2af79959"
down_revision: str | Sequence[str] | None = "670d8e1ac79f"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

SYNCED_TABLES = ("accounts", "balance_snapshots", "connections", "movements", "splits")


def upgrade() -> None:
    """Upgrade schema."""
    op.add_column(
        "users", sa.Column("change_seq", sa.BigInteger(), server_default="0", nullable=False)
    )
    op.execute("UPDATE users SET change_seq = 1")
    for table in SYNCED_TABLES:
        # The default only fills existing rows; new rows always get a version from the listener.
        op.add_column(
            table, sa.Column("version", sa.BigInteger(), server_default="1", nullable=False)
        )
        op.alter_column(table, "version", server_default=None)
        op.create_index(f"ix_{table}_user_id_version", table, ["user_id", "version"], unique=False)


def downgrade() -> None:
    """Downgrade schema."""
    for table in reversed(SYNCED_TABLES):
        op.drop_index(f"ix_{table}_user_id_version", table_name=table)
        op.drop_column(table, "version")
    op.drop_column("users", "change_seq")
