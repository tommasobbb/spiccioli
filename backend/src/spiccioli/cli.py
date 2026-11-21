"""Command line: `uv run spiccioli <command>`.

`sync-due` is the background job: run it every hour from cron or Cloud Scheduler;
the sync policy (6 hours apart, at most 4 a day) decides which connections fetch.
`openapi` writes the API contract that the Swift client is generated from (`make openapi`).
"""

import argparse
import datetime as dt
import logging
from pathlib import Path

from spiccioli.config import get_settings
from spiccioli.contract import openapi_json
from spiccioli.db.session import make_engine, make_session_factory
from spiccioli.services.sync import sync_due_connections
from spiccioli.wiring import build_cipher, build_provider, quiet_noisy_loggers


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="spiccioli")
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("sync-due", help="sync every bank connection that is due")
    openapi = commands.add_parser("openapi", help="write the OpenAPI contract as JSON")
    openapi.add_argument("path", type=Path)
    args = parser.parse_args(argv)

    if args.command == "openapi":
        args.path.write_text(openapi_json())
        return 0

    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(name)s: %(message)s")
    quiet_noisy_loggers()
    if args.command == "sync-due":
        return _sync_due()
    return 1


def _sync_due() -> int:
    settings = get_settings()
    engine = make_engine(settings.database_url)
    try:
        runs = sync_due_connections(
            make_session_factory(engine),
            build_provider(settings),
            build_cipher(settings),
            now=dt.datetime.now(dt.UTC),
            initial_history_days=settings.initial_history_days,
        )
    finally:
        engine.dispose()
    for run in runs:
        print(f"{run.connection_id}: {run.outcome} {run.block or ''} new={run.new_movements}")
    return 0
