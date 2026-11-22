"""The device's own token: check it (the app does when the token is pasted in) and revoke it."""

from fastapi import APIRouter, status

from spiccioli.api.deps import SessionDep, TokenDep
from spiccioli.api.schemas import MeOut
from spiccioli.services.auth import revoke_token

router = APIRouter(tags=["me"])


@router.get("/me")
def get_me(token: TokenDep) -> MeOut:
    return MeOut(user_id=token.user_id, device=token.device)


@router.delete("/me/token", status_code=status.HTTP_204_NO_CONTENT)
def sign_out(session: SessionDep, token: TokenDep) -> None:
    """The app's "Esci": this device's token stops working."""
    revoke_token(session, token.id)
