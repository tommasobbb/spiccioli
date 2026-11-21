"""Application factory.

`create_app()` builds a fresh app with its own engine, so tests can pass different
settings. `app` is the instance served by `fastapi dev` / uvicorn.
"""

from collections.abc import AsyncIterator
from contextlib import asynccontextmanager

from fastapi import FastAPI

from spiccioli.api import api_router
from spiccioli.config import Settings, get_settings
from spiccioli.db.session import make_engine, make_session_factory


def create_app(settings: Settings | None = None) -> FastAPI:
    settings = settings or get_settings()
    engine = make_engine(settings.database_url)

    @asynccontextmanager
    async def lifespan(app: FastAPI) -> AsyncIterator[None]:
        yield
        engine.dispose()

    app = FastAPI(title="Spiccioli API", version="0.1.0", lifespan=lifespan)
    app.state.settings = settings
    app.state.session_factory = make_session_factory(engine)
    app.include_router(api_router)
    return app


app = create_app()
