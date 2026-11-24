"""event suggestions

A "no" can name an event: `suggestion_kind` gains the value `event`. The kind is a VARCHAR with a
CHECK constraint (no Postgres ENUM), so the constraint is recreated with the new list.

Revision ID: 9ef9beab48ff
Revises: 3c1e5f0a7b21
Create Date: 2026-11-24 16:06:48.047610

"""

from collections.abc import Sequence

from alembic import op

# revision identifiers, used by Alembic.
revision: str = "9ef9beab48ff"
down_revision: str | Sequence[str] | None = "3c1e5f0a7b21"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

CONSTRAINT = "ck_dismissed_suggestions_suggestion_kind"  # the full name: wrap in op.f()


def _allow(*kinds: str) -> None:
    values = ", ".join(f"'{kind}'" for kind in kinds)
    op.drop_constraint(op.f(CONSTRAINT), "dismissed_suggestions", type_="check")
    op.create_check_constraint(op.f(CONSTRAINT), "dismissed_suggestions", f"kind IN ({values})")


def upgrade() -> None:
    """Upgrade schema."""
    _allow("merge", "refund", "transfer", "event")


def downgrade() -> None:
    """Downgrade schema."""
    op.execute("DELETE FROM dismissed_suggestions WHERE kind = 'event'")
    _allow("merge", "refund", "transfer")
