"""trip suggestions

A "no" can be about two payments in another currency that the device grouped into a trip:
`suggestion_kind` gains the value `trip`, one row per consecutive pair of the group. The kind is
a VARCHAR with a CHECK constraint (no Postgres ENUM), so the constraint is recreated with the
new list.

Revision ID: b4e8a1c6d2f9
Revises: 7d3b9e1f2a64
Create Date: 2026-11-25 21:00:00.000000

"""

from collections.abc import Sequence

from alembic import op

# revision identifiers, used by Alembic.
revision: str = "b4e8a1c6d2f9"
down_revision: str | Sequence[str] | None = "7d3b9e1f2a64"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

CONSTRAINT = "ck_dismissed_suggestions_suggestion_kind"  # the full name: wrap in op.f()


def _allow(*kinds: str) -> None:
    values = ", ".join(f"'{kind}'" for kind in kinds)
    op.drop_constraint(op.f(CONSTRAINT), "dismissed_suggestions", type_="check")
    op.create_check_constraint(op.f(CONSTRAINT), "dismissed_suggestions", f"kind IN ({values})")


def upgrade() -> None:
    """Upgrade schema."""
    _allow("merge", "refund", "transfer", "event", "funding", "trip")


def downgrade() -> None:
    """Downgrade schema."""
    op.execute("DELETE FROM dismissed_suggestions WHERE kind = 'trip'")
    _allow("merge", "refund", "transfer", "event", "funding")
