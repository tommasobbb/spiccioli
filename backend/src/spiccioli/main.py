"""Application factory and composition root.

`create_app()` wires settings, database, cipher and bank provider. It is the only
place that picks a concrete provider; everything else sees the BankProvider protocol.
`app` is the instance served by `fastapi dev` / uvicorn.
"""

import logging
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager

from fastapi import FastAPI

from spiccioli.api import api_router, callback
from spiccioli.api.errors import register_error_handlers
from spiccioli.config import Settings, get_settings
from spiccioli.crypto import Cipher
from spiccioli.db.session import make_engine, make_session_factory
from spiccioli.providers.base import BankProvider


def build_provider(settings: Settings) -> BankProvider:
    if settings.bank_provider == "enable_banking":
        raise NotImplementedError("the Enable Banking adapter arrives in the next step")
    from spiccioli.providers.fake import FakeProvider

    return FakeProvider.with_sample_data()


def build_cipher(settings: Settings) -> Cipher:
    key = settings.encryption_key.get_secret_value() if settings.encryption_key else None
    return Cipher(key)


def quiet_noisy_loggers() -> None:
    # httpx logs full URLs at INFO, and bank session ids travel in URLs.
    for name in ("httpx", "httpcore"):
        logging.getLogger(name).setLevel(logging.WARNING)


def create_app(settings: Settings | None = None, provider: BankProvider | None = None) -> FastAPI:
    settings = settings or get_settings()
    engine = make_engine(settings.database_url)
    quiet_noisy_loggers()

    @asynccontextmanager
    async def lifespan(app: FastAPI) -> AsyncIterator[None]:
        yield
        engine.dispose()

    app = FastAPI(title="Spiccioli API", version="0.1.0", lifespan=lifespan)
    app.state.settings = settings
    app.state.session_factory = make_session_factory(engine)
    app.state.cipher = build_cipher(settings)
    app.state.provider = provider or build_provider(settings)
    app.include_router(api_router)
    app.include_router(callback.router)
    register_error_handlers(app)
    return app


app = create_app()
