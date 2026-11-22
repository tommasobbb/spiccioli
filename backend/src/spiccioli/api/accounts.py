"""Accounts with their latest balances. Movements reach devices through /v1/changes."""

from fastapi import APIRouter

from spiccioli.api.deps import SessionDep, UserDep
from spiccioli.api.schemas import AccountOut, BalanceOut, amount_str
from spiccioli.services.queries import list_accounts

router = APIRouter(tags=["accounts"])


@router.get("/accounts")
def get_accounts(session: SessionDep, user: UserDep) -> list[AccountOut]:
    return [
        AccountOut(
            id=item.account.id,
            connection_id=item.account.connection_id,
            key=item.account.key,
            name=item.account.name,
            type=item.account.type,
            currency=item.account.currency,
            balances=[
                BalanceOut(
                    amount=amount_str(b.amount),
                    currency=b.currency,
                    balance_type=b.balance_type,
                    observed_at=b.observed_at,
                )
                for b in item.balances
            ],
        )
        for item in list_accounts(session, user)
    ]
