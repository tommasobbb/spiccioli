"""HTTP layer: thin FastAPI routers. Validate input, call a service, return a schema."""

from fastapi import APIRouter, Depends

from spiccioli.api import accounts, changes, connections, health, imports, me
from spiccioli.api.deps import get_current_token

api_router = APIRouter(prefix="/v1")
api_router.include_router(health.router)

# Everything else needs a device token, also routes that do not read the user (the bank list
# uses our Enable Banking quota). FastAPI runs the check once per request, however many asks.
_signed_in = APIRouter(dependencies=[Depends(get_current_token)])
_signed_in.include_router(connections.router)
_signed_in.include_router(accounts.router)
_signed_in.include_router(changes.router)
_signed_in.include_router(imports.router)
_signed_in.include_router(me.router)
api_router.include_router(_signed_in)
