"""advances on splits

Revision ID: 4b03feb66c3e
Revises: 0092c5567526
Create Date: 2026-11-22 21:12:32.016436

"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

# revision identifiers, used by Alembic.
revision: str = "4b03feb66c3e"
down_revision: str | Sequence[str] | None = "0092c5567526"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

# Autogenerate does not see CHECK constraints: these match db/models.py (Split.__table_args__).
_CHECKS = {
    "advance_mode": "advance_mode IN ('equal_split', 'my_part', 'unknown')",
    "advance_only_on_expense": "advance_mode IS NULL OR kind = 'expense'",
    "advance_parts_with_equal_split": (
        "(advance_parts IS NULL) = (advance_mode IS DISTINCT FROM 'equal_split')"
        " AND (advance_parts IS NULL OR advance_parts >= 2)"
    ),
    "advance_my_part_with_my_part": (
        "(advance_my_part IS NULL) = (advance_mode IS DISTINCT FROM 'my_part')"
        " AND (advance_my_part IS NULL OR advance_my_part >= 0)"
    ),
    "advance_closed_on_with_advance": "advance_closed_on IS NULL OR advance_mode IS NOT NULL",
}


def upgrade() -> None:
    """Upgrade schema."""
    op.add_column("splits", sa.Column("advance_mode", sa.String(length=32), nullable=True))
    op.add_column("splits", sa.Column("advance_parts", sa.Integer(), nullable=True))
    op.add_column(
        "splits", sa.Column("advance_my_part", sa.Numeric(precision=19, scale=4), nullable=True)
    )
    op.add_column("splits", sa.Column("advance_closed_on", sa.Date(), nullable=True))
    for name, condition in _CHECKS.items():
        op.create_check_constraint(op.f(f"ck_splits_{name}"), "splits", condition)


def downgrade() -> None:
    """Downgrade schema."""
    for name in _CHECKS:
        op.drop_constraint(op.f(f"ck_splits_{name}"), "splits", type_="check")
    op.drop_column("splits", "advance_closed_on")
    op.drop_column("splits", "advance_my_part")
    op.drop_column("splits", "advance_parts")
    op.drop_column("splits", "advance_mode")
