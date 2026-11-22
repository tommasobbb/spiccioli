"""HTTP layer: thin FastAPI routers. Validate input, call a service, return a schema."""

from fastapi import APIRouter

from spiccioli.api import accounts, changes, connections, health, imports

api_router = APIRouter(prefix="/v1")
api_router.include_router(health.router)
api_router.include_router(connections.router)
api_router.include_router(accounts.router)
api_router.include_router(changes.router)
api_router.include_router(imports.router)
