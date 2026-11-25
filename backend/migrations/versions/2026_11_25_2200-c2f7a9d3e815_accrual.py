"""accrual

A split may count on several months instead of the month of its payment (the yearly car tax:
from March, 12 months): the first of its first month and how many months, both null = the month
of payment. Only an expense, an income or a refund, from 2 to 24 months.

Revision ID: c2f7a9d3e815
Revises: b4e8a1c6d2f9
Create Date: 2026-11-25 22:00:00.000000

"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

# revision identifiers, used by Alembic.
revision: str = "c2f7a9d3e815"
down_revision: str | Sequence[str] | None = "b4e8a1c6d2f9"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

CONSTRAINT = "ck_splits_accrual_on_expense_income_or_refund"  # the full name: wrap in op.f()


def upgrade() -> None:
    """Upgrade schema."""
    op.add_column("splits", sa.Column("accrual_start", sa.Date(), nullable=True))
    op.add_column("splits", sa.Column("accrual_months", sa.Integer(), nullable=True))
    # Autogenerate does not see CHECK constraints on an existing table.
    op.create_check_constraint(
        op.f(CONSTRAINT),
        "splits",
        "(accrual_start IS NULL) = (accrual_months IS NULL)"
        " AND (accrual_start IS NULL OR (kind IN ('expense', 'income', 'refund')"
        " AND EXTRACT(DAY FROM accrual_start) = 1 AND accrual_months BETWEEN 2 AND 24))",
    )


def downgrade() -> None:
    """Downgrade schema."""
    op.drop_constraint(op.f(CONSTRAINT), "splits", type_="check")
    op.drop_column("splits", "accrual_months")
    op.drop_column("splits", "accrual_start")
