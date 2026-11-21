"""Accounts with their latest balances, and movements."""

from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Query

from spiccioli.api.deps import SessionDep, UserDep
from spiccioli.api.schemas import AccountOut, BalanceOut, MovementOut, MovementPage, amount_str
from spiccioli.db.models import Movement
from spiccioli.services.queries import MovementCursor, list_accounts, list_movements

router = APIRouter(tags=["accounts"])


@router.get("/accounts")
def get_accounts(session: SessionDep, user: UserDep) -> list[AccountOut]:
    return [
        AccountOut(
            id=item.account.id,
            connection_id=item.account.connection_id,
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


@router.get("/movements")
def get_movements(
    session: SessionDep,
    user: UserDep,
    account_id: UUID | None = None,
    cursor: str | None = None,
    limit: Annotated[int, Query(ge=1, le=200)] = 50,
) -> MovementPage:
    """Newest first. Pass `next_cursor` back as `cursor` to get the next page."""
    movements, next_cursor = list_movements(
        session,
        user,
        account_id=account_id,
        cursor=MovementCursor.decode(cursor) if cursor else None,
        limit=limit,
    )
    return MovementPage(
        items=[_movement_out(m) for m in movements],
        next_cursor=next_cursor.encode() if next_cursor else None,
    )


def _movement_out(movement: Movement) -> MovementOut:
    return MovementOut(
        id=movement.id,
        account_id=movement.account_id,
        date=movement.date,
        booking_date=movement.booking_date,
        amount=amount_str(movement.amount),
        currency=movement.currency,
        counterparty=movement.counterparty,
        description=movement.description,
        title=movement.title,
        status=movement.status,
        review=movement.review,
    )
