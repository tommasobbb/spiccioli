"""Categories: a tree of at most two levels, of expenses or of income.

The server creates the default set when a user is born (decision log): it is a starting point,
not a choice of meaning. Default categories have a fixed `key`; devices translate the name
from it until the user renames them. The rules below are shared with the Core on the device.
"""

from dataclasses import dataclass
from enum import StrEnum
from uuid import UUID


class CategoryKind(StrEnum):
    EXPENSE = "expense"
    INCOME = "income"


class CategoryProblem(StrEnum):
    """Why a category cannot be placed or written as asked."""

    TOO_DEEP = "too_deep"  # at most a category and its subcategories
    KIND_CHANGED = "kind_changed"  # the kind is fixed once the category exists
    KIND_MISMATCH_PARENT = "kind_mismatch_parent"  # a subcategory has its parent's kind
    NAME_REQUIRED = "name_required"  # only default categories may go without a name


@dataclass(frozen=True, slots=True)
class CategoryNode:
    """What the tree rules need to know about a category."""

    id: UUID
    kind: CategoryKind
    parent_id: UUID | None


def check_category(
    category: CategoryNode,
    *,
    name: str | None,
    is_default: bool,
    previous: CategoryNode | None,
    parent: CategoryNode | None,
    has_children: bool,
) -> CategoryProblem | None:
    """The problem with writing `category` (its kind and parent) over `previous`, if any.

    `parent` is the category its `parent_id` points to; `has_children` tells whether other
    categories point to it.
    """
    if name is None and not is_default:
        return CategoryProblem.NAME_REQUIRED
    if previous is not None and previous.kind != category.kind:
        return CategoryProblem.KIND_CHANGED
    if parent is None:
        return None
    if parent.id == category.id or parent.parent_id is not None or has_children:
        return CategoryProblem.TOO_DEEP
    if parent.kind != category.kind:
        return CategoryProblem.KIND_MISMATCH_PARENT
    return None


def clean_name(name: str | None) -> str | None:
    """Names are trimmed; an empty name is no name."""
    return (name or "").strip() or None


@dataclass(frozen=True, slots=True)
class DefaultCategory:
    key: str
    kind: CategoryKind
    parent: str | None = None  # the parent's key


def _group(kind: CategoryKind, key: str, *children: str) -> tuple[DefaultCategory, ...]:
    return (DefaultCategory(key, kind), *(DefaultCategory(c, kind, key) for c in children))


_E, _I = CategoryKind.EXPENSE, CategoryKind.INCOME

# The starting set. Order among siblings is their position. Never rename a key: devices
# translate names from it, and existing users already have it.
DEFAULT_CATEGORIES: tuple[DefaultCategory, ...] = (
    *_group(_E, "home", "rent", "utilities", "home_maintenance"),
    *_group(_E, "groceries"),
    *_group(_E, "eating_out"),
    *_group(_E, "transport", "fuel", "public_transport", "car"),
    *_group(_E, "health"),
    *_group(_E, "shopping", "clothing", "electronics"),
    *_group(_E, "leisure", "subscriptions", "sport", "travel"),
    *_group(_E, "gifts"),
    *_group(_E, "education"),
    *_group(_E, "taxes_fees", "bank_fees", "taxes"),
    *_group(_E, "other_expense"),
    *_group(_I, "salary"),
    *_group(_I, "meal_vouchers"),
    *_group(_I, "interest"),
    *_group(_I, "other_income"),
)
