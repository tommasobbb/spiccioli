"""Pushing rules: stored and synced as whole values (last writer wins), never run here."""

from decimal import Decimal
from uuid import UUID, uuid7

from sqlalchemy.orm import Session

from spiccioli.db.models import Category, Rule, User
from spiccioli.domain.categories import CategoryKind
from spiccioli.domain.movement import SplitKind
from spiccioli.domain.rules import RuleDirection
from spiccioli.services.changes import pull_changes
from spiccioli.services.mutations import DeleteRule, Outcome, Rejection, UpsertRule
from tests.conftest import NOW
from tests.db.factories import seed
from tests.services.test_push import push


def upsert(
    rule_id: UUID | None = None,
    *,
    text: str | None = "esselunga",
    account_id: UUID | None = None,
    low: str | None = None,
    high: str | None = None,
    category_id: UUID | None = None,
    position: int = 0,
    sure: bool = False,
    kind: SplitKind = SplitKind.EXPENSE,
    transfer_account_id: UUID | None = None,
) -> UpsertRule:
    return UpsertRule(
        uuid7(),
        rule_id or uuid7(),
        position,
        text,
        account_id,
        RuleDirection.OUTFLOW,
        Decimal(low) if low is not None else None,
        Decimal(high) if high is not None else None,
        kind,
        category_id,
        transfer_account_id,
        sure,
    )


def category(db: Session, user: User) -> Category:
    groceries = Category(user_id=user.id, kind=CategoryKind.EXPENSE, name="Spesa", position=0)
    db.add(groceries)
    db.flush()
    return groceries


def test_a_new_rule_is_stored_with_the_device_id(db: Session, user: User) -> None:
    groceries = category(db, user)
    mutation = upsert(text="  Esselunga ", category_id=groceries.id, sure=True)

    [result] = push(db, user, mutation)

    assert result.outcome is Outcome.APPLIED
    rule = db.get_one(Rule, mutation.rule_id)
    assert (rule.text, rule.category_id, rule.sure) == ("Esselunga", groceries.id, True)
    assert rule.direction is RuleDirection.OUTFLOW


def test_an_upsert_overwrites_the_whole_rule(db: Session, user: User) -> None:
    created = upsert(low="1", high="3")
    push(db, user, created)

    push(db, user, upsert(created.rule_id, text="bar", position=4))

    rule = db.get_one(Rule, created.rule_id)
    assert (rule.text, rule.amount_min, rule.amount_max, rule.position) == ("bar", None, None, 4)


def test_a_rule_without_conditions_is_rejected(db: Session, user: User) -> None:
    [result] = push(db, user, upsert(text="  "))

    assert (result.outcome, result.rejection) == (Outcome.REJECTED, Rejection.NO_CONDITION)


def test_an_upside_down_amount_range_is_rejected(db: Session, user: User) -> None:
    [result] = push(db, user, upsert(low="5", high="1"))

    assert result.rejection is Rejection.BAD_AMOUNT_RANGE


def test_an_amount_range_alone_is_a_condition(db: Session, user: User) -> None:
    [result] = push(db, user, upsert(text=None, low="1", high="3"))

    assert result.outcome is Outcome.APPLIED


def test_a_rule_on_an_unknown_account_or_category_is_rejected(db: Session, user: User) -> None:
    [account, cat] = push(db, user, upsert(account_id=uuid7()), upsert(category_id=uuid7()))

    assert account.rejection is Rejection.ACCOUNT_NOT_FOUND
    assert cat.rejection is Rejection.CATEGORY_NOT_FOUND


def test_a_rule_on_one_account_is_stored(db: Session, user: User) -> None:
    account_id = seed(db, user).account_id

    [result] = push(db, user, upsert(text=None, account_id=account_id))

    assert result.outcome is Outcome.APPLIED


def test_a_transfer_rule_names_the_account_the_money_goes_to(db: Session, user: User) -> None:
    cash_id = seed(db, user).account_id
    mutation = upsert(text="prelievo", kind=SplitKind.TRANSFER, transfer_account_id=cash_id)

    [result] = push(db, user, mutation)

    assert result.outcome is Outcome.APPLIED
    assert db.get_one(Rule, mutation.rule_id).transfer_account_id == cash_id
    [pulled] = pull_changes(db, user, since=0, limit=100).rules
    assert pulled.transfer_account_id == cash_id


def test_only_a_transfer_rule_names_an_account(db: Session, user: User) -> None:
    cash_id = seed(db, user).account_id

    [expense, unknown, same] = push(
        db,
        user,
        upsert(transfer_account_id=cash_id),
        upsert(kind=SplitKind.TRANSFER, transfer_account_id=uuid7()),
        upsert(account_id=cash_id, kind=SplitKind.TRANSFER, transfer_account_id=cash_id),
    )

    assert expense.rejection is Rejection.TRANSFER_ACCOUNT_NOT_A_TRANSFER
    assert unknown.rejection is Rejection.ACCOUNT_NOT_FOUND
    assert same.rejection is Rejection.TRANSFER_TO_SAME_ACCOUNT


def test_another_users_rule_cannot_be_touched(db: Session, user: User) -> None:
    other = User(base_currency="EUR")
    db.add(other)
    db.flush()
    theirs = upsert()
    push(db, other, theirs)

    [edit, delete] = push(db, user, upsert(theirs.rule_id), DeleteRule(uuid7(), theirs.rule_id))

    assert (edit.rejection, delete.rejection) == (Rejection.NOT_FOUND, Rejection.NOT_FOUND)


def test_deleting_twice_is_harmless(db: Session, user: User) -> None:
    created = upsert()
    push(db, user, created)

    results = push(
        db, user, DeleteRule(uuid7(), created.rule_id), DeleteRule(uuid7(), created.rule_id)
    )

    assert {r.outcome for r in results} == {Outcome.APPLIED}
    assert db.get_one(Rule, created.rule_id).deleted_at == NOW


def test_a_deleted_rule_cannot_come_back(db: Session, user: User) -> None:
    created = upsert()
    push(db, user, created, DeleteRule(uuid7(), created.rule_id))

    [result] = push(db, user, upsert(created.rule_id))

    assert result.rejection is Rejection.NOT_FOUND


def test_rules_reach_the_devices_deleted_ones_included(db: Session, user: User) -> None:
    kept, deleted = upsert(), upsert(text="bar")
    push(db, user, kept, deleted, DeleteRule(uuid7(), deleted.rule_id))

    changes = pull_changes(db, user, since=0, limit=100)

    pulled = {rule.id: rule.deleted_at for rule in changes.rules}
    assert pulled == {kept.rule_id: None, deleted.rule_id: NOW}
