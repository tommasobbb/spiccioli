"""exchange rates

The ECB reference rates, one row per day and currency (units per euro). Not owned by a user.

Revision ID: 3c1e5f0a7b21
Revises: b6e0419efff2
Create Date: 2026-11-24 17:00:00.000000

"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

# revision identifiers, used by Alembic.
revision: str = "3c1e5f0a7b21"
down_revision: str | Sequence[str] | None = "b6e0419efff2"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """Upgrade schema."""
    op.create_table(
        "exchange_rates",
        sa.Column("date", sa.Date(), nullable=False),
        sa.Column("currency", sa.String(length=3), nullable=False),
        sa.Column("per_eur", sa.Numeric(precision=19, scale=6), nullable=False),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.PrimaryKeyConstraint("date", "currency", name=op.f("pk_exchange_rates")),
    )


def downgrade() -> None:
    """Downgrade schema."""
    op.drop_table("exchange_rates")
