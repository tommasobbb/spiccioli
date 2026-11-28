"""Accounts: the ones the server creates on its own (cash, Satispay), and the manual accounts and
counted balances devices push (cash, meal vouchers, a deposit...)."""

import datetime as dt

from sqlalchemy import select
from sqlalchemy.orm import Session

from spiccioli.db.models import Account, BalanceSnapshot, User
from spiccioli.domain.account import (
    DEFAULT_ACCOUNTS,
    MANUAL_ACCOUNT_TYPES,
    AccountType,
    BalanceType,
    DefaultAccount,
    Feed,
)
from spiccioli.domain.categories import clean_name
from spiccioli.services.mutations import (
    AddBalanceSnapshot,
    MutationResult,
    Rejection,
    RenameAccount,
    UpsertAccount,
)
from spiccioli.services.rates import has_rates


def seed_default_accounts(session: Session, user: User) -> int:
    """Create the cash account if the user never had one (archived or deleted counts as had).
    Idempotent. Returns how many were created."""
    exists = session.scalar(
        select(Account.id).where(Account.user_id == user.id, Account.key == DefaultAccount.CASH)
    )
    if exists is not None:
        return 0
    default_account(session, user, DefaultAccount.CASH)
    return 1


def default_account(session: Session, user: User, key: DefaultAccount) -> Account:
    """The account the server keeps under `key` (even archived), created the first time.
    Callers that may race (two imports at once) hold the lock on the user row."""
    account = session.scalar(select(Account).where(Account.user_id == user.id, Account.key == key))
    if account is None:
        account_type, feed = DEFAULT_ACCOUNTS[key]
        account = Account(
            user_id=user.id,
            key=key,
            name=None,
            type=account_type,
            feed=feed,
            currency=user.base_currency,
        )
        session.add(account)
        session.flush()
    return account


# --- device edits -----------------------------------------------------------------------------


def upsert_account(
    session: Session, user: User, mutation: UpsertAccount, *, now: dt.datetime
) -> MutationResult:
    account = session.get(Account, mutation.account_id)
    if account is not None and (account.user_id != user.id or account.deleted_at is not None):
        return MutationResult.rejected(mutation.id, Rejection.NOT_FOUND)
    if account is not None and account.feed is not Feed.MANUAL:
        return MutationResult.rejected(mutation.id, Rejection.NOT_MANUAL)
    if account is not None and account.type is not mutation.type:
        return MutationResult.rejected(mutation.id, Rejection.TYPE_CHANGED)
    currency = mutation.currency or (account.currency if account else user.base_currency)
    if account is not None and account.currency != currency:
        return MutationResult.rejected(mutation.id, Rejection.CURRENCY_CHANGED)
    if account is None and currency != user.base_currency and not has_rates(session, currency):
        return MutationResult.rejected(mutation.id, Rejection.UNSUPPORTED_CURRENCY)
    if mutation.type not in MANUAL_ACCOUNT_TYPES:
        return MutationResult.rejected(mutation.id, Rejection.TYPE_NOT_MANUAL)
    if not mutation.tracked and mutation.type is not AccountType.CASH:
        return MutationResult.rejected(mutation.id, Rejection.UNTRACKED_NOT_CASH)
    name = clean_name(mutation.name)
    if name is None and (account is None or account.key is None):
        return MutationResult.rejected(mutation.id, Rejection.NAME_REQUIRED)

    if account is None:
        account = Account(
            id=mutation.account_id,
            user_id=user.id,
            type=mutation.type,
            feed=Feed.MANUAL,
            currency=currency,
        )
        session.add(account)
    account.name = name
    account.tracked = mutation.tracked
    if not mutation.archived:
        account.archived_at = None
    elif account.archived_at is None:
        account.archived_at = now
    session.flush()  # a movement later in the batch may use it
    return MutationResult.applied(mutation.id)


def rename_account(session: Session, user: User, mutation: RenameAccount) -> MutationResult:
    """Any feed: the name is the only thing I can change on a bank or file account."""
    account = session.get(Account, mutation.account_id)
    if account is None or account.user_id != user.id or account.deleted_at is not None:
        return MutationResult.rejected(mutation.id, Rejection.NOT_FOUND)
    account.name = clean_name(mutation.name)
    return MutationResult.applied(mutation.id)


def add_balance_snapshot(
    session: Session, user: User, mutation: AddBalanceSnapshot, *, now: dt.datetime
) -> MutationResult:
    """Only on manual accounts: the bank tells the balance of its own accounts. Sending the same
    snapshot again is harmless."""
    existing = session.get(BalanceSnapshot, mutation.snapshot_id)
    if existing is not None:
        ok = existing.user_id == user.id and existing.deleted_at is None
        return MutationResult.applied(mutation.id) if ok else _not_found(mutation)
    account = session.get(Account, mutation.account_id)
    if account is None or account.user_id != user.id or account.deleted_at is not None:
        return _not_found(mutation)
    if account.feed is not Feed.MANUAL:
        return MutationResult.rejected(mutation.id, Rejection.NOT_MANUAL)
    session.add(
        BalanceSnapshot(
            id=mutation.snapshot_id,
            user_id=user.id,
            account_id=account.id,
            amount=mutation.amount,
            currency=account.currency,
            balance_type=BalanceType.BOOKED,
            observed_at=mutation.observed_at,
        )
    )
    return MutationResult.applied(mutation.id)


def _not_found(mutation: AddBalanceSnapshot) -> MutationResult:
    return MutationResult.rejected(mutation.id, Rejection.ACCOUNT_NOT_FOUND)
