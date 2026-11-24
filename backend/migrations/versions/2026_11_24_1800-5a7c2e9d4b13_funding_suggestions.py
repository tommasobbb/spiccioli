"""funding suggestions

A "no" can be about a card payment that topped up a wallet (PayPal, case 3): `suggestion_kind`
gains the value `funding`. The kind is a VARCHAR with a CHECK constraint (no Postgres ENUM), so
the constraint is recreated with the new list.

Revision ID: 5a7c2e9d4b13
Revises: 9ef9beab48ff
Create Date: 2026-11-24 18:00:00.000000

"""

from collections.abc import Sequence

from alembic import op

# revision identifiers, used by Alembic.
revision: str = "5a7c2e9d4b13"
down_revision: str | Sequence[str] | None = "9ef9beab48ff"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

CONSTRAINT = "ck_dismissed_suggestions_suggestion_kind"  # the full name: wrap in op.f()


def _allow(*kinds: str) -> None:
    values = ", ".join(f"'{kind}'" for kind in kinds)
    op.drop_constraint(op.f(CONSTRAINT), "dismissed_suggestions", type_="check")
    op.create_check_constraint(op.f(CONSTRAINT), "dismissed_suggestions", f"kind IN ({values})")


def upgrade() -> None:
    """Upgrade schema."""
    _allow("merge", "refund", "transfer", "event", "funding")


def downgrade() -> None:
    """Downgrade schema."""
    op.execute("DELETE FROM dismissed_suggestions WHERE kind = 'funding'")
    _allow("merge", "refund", "transfer", "event")
