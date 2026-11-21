"""Classification rules: "if a movement looks like X, it means Y".

Rules are data: the server stores and syncs them, the Core on the device runs them (decision
log, "Le regole viaggiano tra i dispositivi e girano sul telefono"). The server only checks
that a rule is well formed; the same checks live in the Core.
"""

from decimal import Decimal
from enum import StrEnum
from uuid import UUID


class RuleDirection(StrEnum):
    """Which movements a rule looks at, by the sign of their amount."""

    ANY = "any"
    OUTFLOW = "outflow"  # money leaving the account (negative amount)
    INFLOW = "inflow"


class RuleProblem(StrEnum):
    NO_CONDITION = "no_condition"  # a rule with no condition would classify everything
    BAD_AMOUNT_RANGE = "bad_amount_range"  # negative bounds, or min above max


def check_rule(
    *,
    text: str | None,
    account_id: UUID | None,
    amount_min: Decimal | None,
    amount_max: Decimal | None,
) -> RuleProblem | None:
    """The problem with a rule's conditions, if any. Amounts bound the absolute base amount."""
    if any(bound is not None and bound < 0 for bound in (amount_min, amount_max)):
        return RuleProblem.BAD_AMOUNT_RANGE
    if amount_min is not None and amount_max is not None and amount_min > amount_max:
        return RuleProblem.BAD_AMOUNT_RANGE
    if clean_text(text) is None and account_id is None and amount_min is amount_max is None:
        return RuleProblem.NO_CONDITION
    return None


def clean_text(text: str | None) -> str | None:
    """The text a rule looks for, trimmed; empty means no text condition."""
    return (text or "").strip() or None
