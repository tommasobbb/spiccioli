"""home cards

The cards of my Home, in order, on every device (null = the app's own choice).

Revision ID: f1d60b8c47ae
Revises: a744882bae34
Create Date: 2026-12-02 18:00:00.000000

"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op
from sqlalchemy.dialects import postgresql

# revision identifiers, used by Alembic.
revision: str = "f1d60b8c47ae"
down_revision: str | Sequence[str] | None = "a744882bae34"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """Upgrade schema."""
    op.add_column(
        "preferences",
        sa.Column("home_cards", postgresql.JSONB(none_as_null=True), nullable=True),
    )


def downgrade() -> None:
    """Downgrade schema."""
    op.drop_column("preferences", "home_cards")
