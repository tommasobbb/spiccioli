"""Category tree rules and the default set."""

from collections import Counter
from uuid import UUID, uuid7

import pytest

from spiccioli.domain.categories import (
    DEFAULT_CATEGORIES,
    CategoryKind,
    CategoryNode,
    CategoryProblem,
    check_category,
    clean_name,
)

EXPENSE, INCOME = CategoryKind.EXPENSE, CategoryKind.INCOME


def node(kind: CategoryKind = EXPENSE, parent: UUID | None = None) -> CategoryNode:
    return CategoryNode(uuid7(), kind, parent)


def check(
    category: CategoryNode,
    *,
    name: str | None = "Pizza",
    is_default: bool = False,
    previous: CategoryNode | None = None,
    parent: CategoryNode | None = None,
    has_children: bool = False,
) -> CategoryProblem | None:
    return check_category(
        category,
        name=name,
        is_default=is_default,
        previous=previous,
        parent=parent,
        has_children=has_children,
    )


def test_a_top_level_category_is_fine() -> None:
    assert check(node()) is None


def test_a_subcategory_of_a_top_level_one_with_its_kind_is_fine() -> None:
    parent = node()
    assert check(node(parent=parent.id), parent=parent) is None


def test_a_category_needs_a_name_unless_it_is_a_default_one() -> None:
    assert check(node(), name=None) is CategoryProblem.NAME_REQUIRED
    assert check(node(), name=None, is_default=True) is None


def test_the_kind_never_changes() -> None:
    previous = node(EXPENSE)
    changed = CategoryNode(previous.id, INCOME, None)
    assert check(changed, previous=previous) is CategoryProblem.KIND_CHANGED


def test_a_subcategory_has_the_kind_of_its_parent() -> None:
    parent = node(INCOME)
    assert check(node(EXPENSE, parent.id), parent=parent) is CategoryProblem.KIND_MISMATCH_PARENT


@pytest.mark.parametrize("case", ["parent_is_a_subcategory", "has_children", "own_parent"])
def test_the_tree_has_at_most_two_levels(case: str) -> None:
    grandparent = node()
    category = node()
    match case:
        case "parent_is_a_subcategory":
            parent = node(parent=grandparent.id)
            problem = check(node(parent=parent.id), parent=parent)
        case "has_children":
            problem = check(node(parent=grandparent.id), parent=grandparent, has_children=True)
        case _:
            problem = check(category, parent=category)
    assert problem is CategoryProblem.TOO_DEEP


@pytest.mark.parametrize(("raw", "clean"), [("  Pizza ", "Pizza"), ("   ", None), (None, None)])
def test_names_are_trimmed_and_empty_means_none(raw: str | None, clean: str | None) -> None:
    assert clean_name(raw) == clean


def test_default_keys_are_unique() -> None:
    keys = Counter(c.key for c in DEFAULT_CATEGORIES)
    assert [key for key, count in keys.items() if count > 1] == []


def test_default_subcategories_follow_the_tree_rules() -> None:
    by_key = {c.key: c for c in DEFAULT_CATEGORIES}
    for category in DEFAULT_CATEGORIES:
        if category.parent is None:
            continue
        parent = by_key[category.parent]
        assert parent.parent is None, category.key
        assert parent.kind is category.kind, category.key
        assert DEFAULT_CATEGORIES.index(parent) < DEFAULT_CATEGORIES.index(category)
