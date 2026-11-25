"""transfer amount

A transfer split toward a manual account in another currency says what arrived there, in that
account's currency (-92.30 € out of the bank, +100 USD in the dollar cash): the generated half
takes it. Only a transfer with its account may have one.

Revision ID: 7d3b9e1f2a64
Revises: 5a7c2e9d4b13
Create Date: 2026-11-25 19:00:00.000000

"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

# revision identifiers, used by Alembic.
revision: str = "7d3b9e1f2a64"
down_revision: str | Sequence[str] | None = "5a7c2e9d4b13"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

CONSTRAINT = "ck_splits_transfer_amount_only_on_transfer"  # the full name: wrap in op.f()


def upgrade() -> None:
    """Upgrade schema."""
    op.add_column("splits", sa.Column("transfer_amount", sa.Numeric(19, 4), nullable=True))
    # Autogenerate does not see CHECK constraints on an existing table.
    op.create_check_constraint(
        op.f(CONSTRAINT),
        "splits",
        "transfer_amount IS NULL OR (kind = 'transfer' AND transfer_account_id IS NOT NULL)",
    )


def downgrade() -> None:
    """Downgrade schema."""
    op.drop_constraint(op.f(CONSTRAINT), "splits", type_="check")
    op.drop_column("splits", "transfer_amount")
