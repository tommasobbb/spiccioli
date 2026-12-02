# Backend

Python 3.14 · uv · FastAPI · SQLAlchemy 2 (sync) + psycopg 3 · Alembic · Postgres 18 · pytest · ruff · mypy (strict) · import-linter.

## Layers (`src/spiccioli/`)

```
domain/     pure rules: Money, BankRow, fingerprint, consent, sync_policy, pending, categories
            (tree rules + DEFAULT_CATEGORIES: never rename a key, devices translate it), advances
            (the shape of an advance and of a refund's allocations; what they mean is the Core's),
            accrual (the months a split counts in: from the 1st, 2–24 months, only on an expense,
            an income or a refund; how it is spread is the Core's), rates (to_base: the last ECB rate on or before the day, crossed through the euro,
            rounded half up; MissingRateError), enums.
            No fastapi/pydantic/sqlalchemy/httpx, no other layer.
importers/  raw source row → BankRow, pure functions, one module per source (enable_banking.py,
            satispay.py: the .xlsx export, read with the stdlib; the meal-voucher part of a row).
providers/  bank adapters behind the `BankProvider` Protocol (base.py): enable_banking/, fake.py.
            Return domain objects; know nothing about the database or HTTP.
rates/      exchange-rate sources behind the `RateSource` Protocol (base.py): ecb.py (the ECB's
            daily and 90-day XML files). Same rules as providers.
services/   use cases: connections (authorize, callback, renew, disconnect), sync, ingest,
            queries, changes (device sync: pull by version, pages cut between versions),
            mutations (what devices push + the answers) and push (applies a batch in order;
            a split's advance with its debtors, a refund's allocations and sender come inside
            `replace_splits`), people (free names the device creates: `upsert_person`),
            events (trips the device creates, archived or deleted: `upsert_event`, `delete_event` takes a deleted one off its splits),
            preferences (one synced row per user, made here; one mutation per field:
            `set_tracking_start`, the first payment day the app shows, and `set_home_cards`, the
            Home's cards as opaque texts: meaning, only synced),
            suggestions (my "no"s, kept and synced: merge, refund, transfer, event = a movement
            and an event, funding = a card payment and the PayPal one it paid, trip = two
            consecutive payments abroad the device grouped; linking two transfer halves). A generated half goes to a manual account or a bank-fed wallet
            (PayPal: in the base currency, its own is `XXX`; a manual account in another currency:
            the split's `transfer_amount`), halves (the base value of a half: linked between two
            currencies, the receiving one mirrors what left, at link, unlink and bank changes),
            rates (refresh_rates: only the days not stored yet; rates_for: one query per import),
            categories (seeds the default set, idempotent by key), imports (a Satispay file → the
            server-made `satispay` + `satispay_meal_vouchers` accounts, via ingest),
            users (one user for now, the owner: `get_or_create_owner`), auth (device tokens:
            32 random bytes, only the SHA-256 stored, one per device, revoked by deleting the row).
            Orchestrate domain + db + provider. Never commit: the caller owns the transaction.
db/         `Base` + mixins (base.py), all ORM models (models.py), engine/session.
            versioning.py: a before_flush listener stamps every `SyncedMixin` row with the owner's
            next `version` (one per transaction, taken under a lock on the user row, so versions
            commit in order). Devices pull "changes after version X". Synced rows are never
            hard-deleted: set `deleted_at`. A split stamps its movement; a refund allocation
            (one row per refund/expense pair, revived when matched again) stamps its refund split,
            an advance debtor (one row per split/person, revived the same way) its expense split.
api/        thin routers under /v1 (+ /connections/callback, outside /v1 because it is registered
            with the bank). Every /v1 router but health is included with `get_current_token`
            (api/__init__.py): `Authorization: Bearer <device token>`, else 401 `not_authenticated`.
            deps.py = Depends (session, token, user, provider, cipher, now); schemas.py =
            the contract with the app; errors.py = service errors → HTTP status.
wiring.py   composition root: the only place that picks a concrete provider.
app.py      create_app(settings, provider=None). main.py = the served app. cli.py = `spiccioli sync-due`,
            `spiccioli rates`, `spiccioli openapi PATH`, `spiccioli token create|list|revoke` (device tokens).
            contract.py = the OpenAPI contract for the Swift client
            (nullable fields rewritten as optional: swift-openapi-generator drops `anyOf [X, null]`).
            Operation ids are the endpoint function names: they become Swift method names.
```

The import-linter contracts in pyproject.toml enforce these boundaries (`uv run lint-imports`, also a test).
When you add a layer or a provider, extend the contracts.

## Bank sync, in one paragraph

A connection is a consent at a bank (180 days, state derived from `expires_at`). `services/sync.py`
gates every attempt with `domain/sync_policy.py` (pull to refresh sends the user's IP and
User-Agent as PSU headers, so it skips the bank's 4 fetches/24h and only waits 1 minute; scheduled
and initial syncs: max 4 unattended fetches/24h, scheduled 6h apart; a bank that refuses the PSU
headers is read without them and that fetch counts, `SyncRun.psu_present` = false), fetches balances and transactions from `date_from` (first sync: `INITIAL_HISTORY_DAYS`;
then last sync − 7 days; an account that never imported a row gets the initial history), and
`services/ingest.py` turns BankRows into SourceRecord → Movement +
one neutral Split (a Satispay row paid partly with meal vouchers: two movements, one per account,
from one SourceRecord). A row is known by `entry_reference` (Enable Banking's stable id; never
`transaction_id`) or else by fingerprint. Booked facts are never rewritten; pending rows update in
place and settle into the same movement. A movement's `base_amount` (in `User.base_currency`) is
fixed when it is born with the rate of its payment date, and recomputed only if the amount changes;
an account with a row that has no rate is skipped for that run (better late than wrong).
`sync-due` downloads the ECB rates first. Every attempt is a `SyncRun`.

## Commands (from `backend/`)

- `uv run pytest` — tests (needs `make db` at the root). They use the `spiccioli_test` database, created, migrated and emptied automatically.
- `uv run ruff check . && uv run ruff format --check . && uv run mypy && uv run lint-imports`
- `uv add <pkg>` / `uv add --dev <pkg>` — never pip. Commit `uv.lock`.
- `uv run alembic revision --autogenerate -m "..."` then **read the generated migration** before applying; `uv run alembic upgrade head`.
- After changing routes or schemas: `make openapi` at the root (a test fails until you do).
- `uv run spiccioli sync-due` — the background job (hourly; in production a scheduled Fly Machine).
- Real bank locally: `BANK_PROVIDER=enable_banking` in .env, then `make api-https` at the root and open https://localhost:8000/docs.

## Production (Fly.io + Supabase)

- API: the Fly app in `fly.toml` (region `arn`, one Machine that stops when idle), https://spiccioli.fly.dev.
  Database: Supabase in Stockholm (eu-north-1) through the **session pooler** (IPv4, port 5432, user `postgres.<ref>`);
  the direct connection is IPv6-only and transaction mode (6543) breaks prepared statements.
- Deploy: `.github/workflows/deploy.yml` after the backend checks pass on main (or `workflow_dispatch`).
  `release_command` runs `alembic upgrade head` first; a failed migration stops the deploy.
- Hourly sync: a scheduled Machine (metadata `role=sync-due`, `--restart no`) that
  `scripts/fly-sync-machine.sh IMAGE` recreates on every deploy. An exit 1 shows only in `fly logs`.
- Secrets (`fly secrets set`, never in fly.toml): `DATABASE_URL` (`postgresql+psycopg://…`),
  `ENCRYPTION_KEY`, `ENABLE_BANKING_APPLICATION_ID`, `ENABLE_BANKING_PRIVATE_KEY_PEM`.
  GitHub secret `FLY_API_TOKEN` = `fly tokens create deploy`.
- Useful: `fly logs`, `fly status`, `fly machines list`, `fly ssh console -C "spiccioli token create iPhone"`.

## Conventions

- Money: `spiccioli.domain.money.Money`; DB `numeric(19,4)` + currency; API schemas expose amounts as `str` (`amount_str`).
- Timestamps: `datetime.now(UTC)`; DB columns `DateTime(timezone=True)`. Calendar days are `date` / `Date`.
- IDs: `uuid.uuid7()` (stdlib since 3.14). Enums: `StrEnum` stored as VARCHAR + CHECK (`enum_column`).
- Error messages from providers/importers never contain amounts, names, IBANs, session or account ids.
- Tests: domain/importer tests need no database; service tests use `db`, `user`, `provider` (FakeProvider), `cipher`; API tests use `client` (signed in as the owner) or `anonymous_client`. Provider tests use `httpx.MockTransport`. Name tests after the behavior.
- Docker: `docker build -t spiccioli-backend .` — the image serves on `$PORT` (default 8000) as a non-root user.
