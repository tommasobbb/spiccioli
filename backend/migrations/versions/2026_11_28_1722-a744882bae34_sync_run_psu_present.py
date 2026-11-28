"""sync run psu present

Pull to refresh tells the bank the user is present: those fetches no longer count toward the
4 a day. Existing runs had no headers, so they all count (false).

Revision ID: a744882bae34
Revises: eafafdab15b6
Create Date: 2026-11-28 17:22:23.170556

"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

# revision identifiers, used by Alembic.
revision: str = "a744882bae34"
down_revision: str | Sequence[str] | None = "eafafdab15b6"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """Upgrade schema."""
    op.add_column(
        "sync_runs",
        sa.Column("psu_present", sa.Boolean(), server_default=sa.text("false"), nullable=False),
    )


def downgrade() -> None:
    """Downgrade schema."""
    op.drop_column("sync_runs", "psu_present")
