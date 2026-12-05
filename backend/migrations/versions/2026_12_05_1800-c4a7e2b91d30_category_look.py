"""category look

The icon and pastel the user chose for a category (null = the app's default look).

Revision ID: c4a7e2b91d30
Revises: f1d60b8c47ae
Create Date: 2026-12-05 18:00:00.000000

"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

# revision identifiers, used by Alembic.
revision: str = "c4a7e2b91d30"
down_revision: str | Sequence[str] | None = "f1d60b8c47ae"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """Upgrade schema."""
    op.add_column("categories", sa.Column("symbol", sa.String(length=64), nullable=True))
    op.add_column("categories", sa.Column("color", sa.String(length=16), nullable=True))


def downgrade() -> None:
    """Downgrade schema."""
    op.drop_column("categories", "color")
    op.drop_column("categories", "symbol")
