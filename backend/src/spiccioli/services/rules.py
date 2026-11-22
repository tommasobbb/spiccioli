"""Rules on the server: stored and synced, never run here (they run in the Core).

The server checks what it can without knowing meaning: the rule is well formed, and its
account and category exist and are the user's. Whether the category fits the kind is meaning,
so the Core checks it (as for splits).
"""

import datetime as dt
from uuid import UUID

from sqlalchemy.orm import Session

from spiccioli.db.base import OwnedMixin
from spiccioli.db.models import Account, Category, Rule, User
from spiccioli.domain.rules import check_rule, clean_text
from spiccioli.services.mutations import DeleteRule, MutationResult, Rejection, UpsertRule


def upsert_rule(
    session: Session, user: User, mutation: UpsertRule, *, now: dt.datetime
) -> MutationResult:
    rule = session.get(Rule, mutation.rule_id)
    if rule is not None and (rule.user_id != user.id or rule.deleted_at is not None):
        return MutationResult.rejected(mutation.id, Rejection.NOT_FOUND)
    problem = check_rule(
        text=mutation.text,
        account_id=mutation.account_id,
        amount_min=mutation.amount_min,
        amount_max=mutation.amount_max,
        kind=mutation.kind,
        transfer_account_id=mutation.transfer_account_id,
    )
    if problem is not None:
        return MutationResult.rejected(mutation.id, Rejection(problem.value))
    accounts = (mutation.account_id, mutation.transfer_account_id)
    if any(a is not None and not _owned(session, user, Account, a) for a in accounts):
        return MutationResult.rejected(mutation.id, Rejection.ACCOUNT_NOT_FOUND)
    if mutation.category_id is not None and not _owned(
        session, user, Category, mutation.category_id
    ):
        return MutationResult.rejected(mutation.id, Rejection.CATEGORY_NOT_FOUND)

    if rule is None:
        rule = Rule(id=mutation.rule_id, user_id=user.id)
        session.add(rule)
    rule.position = mutation.position
    rule.text = clean_text(mutation.text)
    rule.account_id = mutation.account_id
    rule.direction = mutation.direction
    rule.amount_min = mutation.amount_min
    rule.amount_max = mutation.amount_max
    rule.kind = mutation.kind
    rule.category_id = mutation.category_id
    rule.transfer_account_id = mutation.transfer_account_id
    rule.sure = mutation.sure
    return MutationResult.applied(mutation.id)


def delete_rule(
    session: Session, user: User, mutation: DeleteRule, *, now: dt.datetime
) -> MutationResult:
    """Deleting twice is fine: the rule is gone either way."""
    rule = session.get(Rule, mutation.rule_id)
    if rule is None or rule.user_id != user.id:
        return MutationResult.rejected(mutation.id, Rejection.NOT_FOUND)
    if rule.deleted_at is None:
        rule.deleted_at = now
    return MutationResult.applied(mutation.id)


def _owned[T: OwnedMixin](session: Session, user: User, model: type[T], id_: UUID) -> bool:
    row = session.get(model, id_)
    return row is not None and row.user_id == user.id and row.deleted_at is None
