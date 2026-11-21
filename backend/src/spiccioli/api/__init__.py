"""HTTP layer: thin FastAPI routers. Validate input, call a service, return a schema."""

from fastapi import APIRouter

from spiccioli.api import health

api_router = APIRouter(prefix="/v1")
api_router.include_router(health.router)
