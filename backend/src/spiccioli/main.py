"""The app served by `fastapi dev` / uvicorn (`spiccioli.main:app`), configured from .env."""

from spiccioli.app import create_app

app = create_app()
