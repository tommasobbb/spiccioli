"""baseline

Revision ID: 428a6d9cb18b
Revises:
Create Date: 2026-11-21 14:17:20.433695

"""

from collections.abc import Sequence

# revision identifiers, used by Alembic.
revision: str = "428a6d9cb18b"
down_revision: str | Sequence[str] | None = None
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    """Upgrade schema."""
    pass


def downgrade() -> None:
    """Downgrade schema."""
    pass
