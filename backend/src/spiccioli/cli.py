"""Command line: `uv run spiccioli <command>`.

`sync-due` is the background job: run it every hour from cron or Cloud Scheduler;
it first downloads the exchange rates published since the last run, then the sync policy
(6 hours apart, at most 4 a day without the user; pull to refresh doesn't count) decides which
connections fetch.
`rates` downloads the exchange rates only (`make rates`).
`openapi` writes the API contract that the Swift client is generated from (`make openapi`).
`token create|list|revoke` manages the device tokens the app signs in with (`make token`).
"""

import argparse
import datetime as dt
import logging
from pathlib import Path
from uuid import UUID

from sqlalchemy.orm import Session, sessionmaker

from spiccioli.config import get_settings
from spiccioli.contract import openapi_json
from spiccioli.db.session import make_engine, make_session_factory
from spiccioli.rates.base import RateSourceError
from spiccioli.services.auth import issue_token, list_tokens, revoke_token
from spiccioli.services.errors import NotFoundError
from spiccioli.services.rates import refresh_rates
from spiccioli.services.sync import sync_due_connections
from spiccioli.services.users import get_or_create_owner
from spiccioli.wiring import (
    build_cipher,
    build_provider,
    build_rate_source,
    quiet_noisy_loggers,
)

logger = logging.getLogger(__name__)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="spiccioli")
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("sync-due", help="sync every bank connection that is due")
    commands.add_parser("rates", help="download the exchange rates published since the last run")
    openapi = commands.add_parser("openapi", help="write the OpenAPI contract as JSON")
    openapi.add_argument("path", type=Path)
    token = commands.add_parser("token", help="manage the tokens devices sign in with")
    token_commands = token.add_subparsers(dest="token_command", required=True)
    create = token_commands.add_parser("create", help="make a token for a device")
    create.add_argument("device", help='a name to recognize it, e.g. "iPhone"')
    token_commands.add_parser("list", help="list the devices that have a token")
    revoke = token_commands.add_parser("revoke", help="stop a device's token from working")
    revoke.add_argument("id", type=UUID)
    args = parser.parse_args(argv)

    if args.command == "openapi":
        args.path.write_text(openapi_json())
        return 0

    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(name)s: %(message)s")
    quiet_noisy_loggers()
    if args.command == "sync-due":
        return _sync_due()
    if args.command == "rates":
        return _rates()
    if args.command == "token":
        return _token(args)
    return 1


def _sync_due() -> int:
    settings = get_settings()
    engine = make_engine(settings.database_url)
    session_factory = make_session_factory(engine)
    try:
        # A failure here is not fatal: accounts in a foreign currency wait for the next run.
        _refresh_rates(session_factory)
        report = sync_due_connections(
            session_factory,
            build_provider(settings),
            build_cipher(settings),
            now=dt.datetime.now(dt.UTC),
            initial_history_days=settings.initial_history_days,
        )
    finally:
        engine.dispose()
    for run in report.runs:
        print(f"{run.connection_id}: {run.outcome} {run.block or ''} new={run.new_movements}")
    for connection_id in report.crashed:
        print(f"{connection_id}: crashed (see the log)")
    # Non-zero so the scheduler flags a bug; a FAILED run (expired consent, bank down) is not one.
    return 1 if report.crashed else 0


def _rates() -> int:
    engine = make_engine(get_settings().database_url)
    try:
        return 0 if _refresh_rates(make_session_factory(engine)) else 1
    finally:
        engine.dispose()


def _refresh_rates(session_factory: sessionmaker[Session]) -> bool:
    try:
        with session_factory.begin() as session:
            days = refresh_rates(session, build_rate_source(), dt.datetime.now(dt.UTC).date())
    except RateSourceError as error:
        logger.warning("exchange rates not updated: %s", error)
        return False
    print(f"exchange rates: {days} new day(s)")
    return True


def _token(args: argparse.Namespace) -> int:
    engine = make_engine(get_settings().database_url)
    try:
        with make_session_factory(engine).begin() as session:
            if args.token_command == "create":
                token, plain = issue_token(session, get_or_create_owner(session), args.device)
                print(f"Token for {token.device}: paste it into the app. It is shown only now.")
                print(plain)
            elif args.token_command == "list":
                for token in list_tokens(session):
                    print(f"{token.id}  {token.device}  created {token.created_at:%Y-%m-%d}")
            else:
                revoke_token(session, args.id)
                print("Revoked.")
    except NotFoundError:
        print("No token with that id (see `spiccioli token list`).")
        return 1
    finally:
        engine.dispose()
    return 0
