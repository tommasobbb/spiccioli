# Backend

Python 3.14 · uv · FastAPI · SQLAlchemy 2 (sync) + psycopg 3 · Alembic · Postgres 18 · pytest · ruff · mypy (strict) · import-linter.

## Layers (`src/spiccioli/`)

```
domain/     pure logic: Money, fingerprint, normalization. No fastapi/pydantic/sqlalchemy/httpx imports.
services/   use cases (sync a connection, import a CSV): orchestrate domain + db + providers.   [first feature]
providers/  bank adapters: `BankProvider` Protocol, enable_banking, fake.                    [first feature]
importers/  raw source row → common normalized row, one module per source.                   [first feature]
db/         engine/session, `Base` (with naming convention), ORM models in db/models.py.
api/        thin routers: validate input, call a service, return a Pydantic schema. deps.py holds `Depends`.
config.py   `Settings` (pydantic-settings, reads the repo-root .env).
main.py     `create_app(settings)`: builds engine + session factory on `app.state`.
```

Allowed direction: `api → services → domain`; `db` and `providers` are adapters used by services.
When you add a layer, add its contract in `[tool.importlinter]` in pyproject.toml.

## Commands (from `backend/`)

- `uv run pytest` — tests (needs `make db` at the root). Tests use the `spiccioli_test` database, created and migrated automatically.
- `uv run ruff check . && uv run ruff format --check . && uv run mypy && uv run lint-imports`
- `uv add <pkg>` / `uv add --dev <pkg>` — never pip. Commit `uv.lock`.
- `uv run alembic revision --autogenerate -m "..."` then **read the generated migration** before applying; `uv run alembic upgrade head`.

## Conventions

- Money: `spiccioli.domain.money.Money`; Pydantic schemas expose amounts as `str`.
- Timestamps: `datetime.now(UTC)`; DB columns `DateTime(timezone=True)`. Calendar days are `date` / `Date`.
- IDs: `uuid.uuid7()` (stdlib since 3.14).
- Tests: domain tests need no database; API/service tests use the `client` fixture against real Postgres. Name tests after the behavior (`test_numeric_json_amount_is_rejected`).
- Docker: `docker build -t spiccioli-backend .` — the image serves on `$PORT` (default 8000) as a non-root user.
