"""Application factory.

`create_app()` wires settings, database, cipher and bank provider into a FastAPI app.
Tests call it with their own settings and a fake provider.
"""

from collections.abc import AsyncIterator
from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.routing import APIRoute

from spiccioli.api import api_router, callback
from spiccioli.api.errors import register_error_handlers
from spiccioli.config import Settings, get_settings
from spiccioli.db.session import make_engine, make_session_factory
from spiccioli.providers.base import BankProvider
from spiccioli.wiring import build_cipher, build_provider, quiet_noisy_loggers


def create_app(settings: Settings | None = None, provider: BankProvider | None = None) -> FastAPI:
    settings = settings or get_settings()
    engine = make_engine(settings.database_url)
    quiet_noisy_loggers()

    @asynccontextmanager
    async def lifespan(app: FastAPI) -> AsyncIterator[None]:
        yield
        engine.dispose()

    app = FastAPI(
        title="Spiccioli API",
        version="0.1.0",
        lifespan=lifespan,
        generate_unique_id_function=_operation_id,
    )
    app.state.settings = settings
    app.state.session_factory = make_session_factory(engine)
    app.state.cipher = build_cipher(settings)
    app.state.provider = provider or build_provider(settings)
    app.include_router(api_router)
    app.include_router(callback.router)
    register_error_handlers(app)
    return app


def _operation_id(route: APIRoute) -> str:
    """The endpoint function name ("get_movements"): the method name in the Swift client."""
    return route.name
