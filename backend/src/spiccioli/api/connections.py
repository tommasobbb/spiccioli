"""Bank connections and their syncs."""

import datetime as dt
from uuid import UUID

from fastapi import APIRouter, Request, Response, status

from spiccioli.api.deps import CipherDep, NowDep, ProviderDep, SessionDep, SettingsDep, UserDep
from spiccioli.api.schemas import (
    AuthorizationOut,
    ConnectionCreate,
    ConnectionOut,
    InstitutionOut,
    SyncRunOut,
)
from spiccioli.db.models import Connection, SyncRun
from spiccioli.domain.consent import consent_status
from spiccioli.domain.sync_policy import SyncTrigger
from spiccioli.providers.base import PsuContext
from spiccioli.services import connections as service
from spiccioli.services.sync import sync_connection

router = APIRouter(tags=["connections"])


@router.get("/institutions")
def list_institutions(provider: ProviderDep, country: str = "IT") -> list[InstitutionOut]:
    return [
        InstitutionOut(name=i.name, country=i.country, logo_url=i.logo_url)
        for i in provider.list_institutions(country.upper())
    ]


@router.post("/connections", status_code=status.HTTP_201_CREATED)
def create_connection(
    body: ConnectionCreate, session: SessionDep, provider: ProviderDep, user: UserDep, now: NowDep
) -> AuthorizationOut:
    """Start connecting a bank: open `authorization_url` in a browser to give consent."""
    start = service.start_connection(
        session, provider, user, institution=body.institution, country=body.country, now=now
    )
    return AuthorizationOut(
        connection_id=start.connection_id, authorization_url=start.authorization_url
    )


@router.get("/connections")
def list_connections(
    session: SessionDep, provider: ProviderDep, user: UserDep, now: NowDep
) -> list[ConnectionOut]:
    return [_connection_out(c, now) for c in service.list_connections(session, provider, user)]


@router.post("/connections/{connection_id}/sync")
def sync(
    connection_id: UUID,
    request: Request,
    session: SessionDep,
    provider: ProviderDep,
    cipher: CipherDep,
    settings: SettingsDep,
    user: UserDep,
    now: NowDep,
) -> SyncRunOut:
    """Pull to refresh. The user is present: the bank gets their IP and User-Agent and the fetch
    does not count toward the 4 a day; only one a minute per connection (else `too_soon`).
    A bank that refuses those headers is read without them, and then it counts."""
    connection = service.get_connection(session, user, connection_id)
    run = sync_connection(
        session,
        provider,
        cipher,
        connection,
        SyncTrigger.MANUAL,
        now=now,
        initial_history_days=settings.initial_history_days,
        psu=_psu(request),
    )
    return sync_run_out(run)


@router.post("/connections/{connection_id}/reauthorize")
def reauthorize(
    connection_id: UUID, session: SessionDep, provider: ProviderDep, user: UserDep, now: NowDep
) -> AuthorizationOut:
    """Renew the consent (about every 6 months). Accounts and movements are kept."""
    start = service.reauthorize(session, provider, user, connection_id, now=now)
    return AuthorizationOut(
        connection_id=start.connection_id, authorization_url=start.authorization_url
    )


@router.delete("/connections/{connection_id}", status_code=status.HTTP_204_NO_CONTENT)
def disconnect(
    connection_id: UUID,
    session: SessionDep,
    provider: ProviderDep,
    cipher: CipherDep,
    user: UserDep,
    now: NowDep,
    purge: bool = False,
) -> Response:
    """Disconnect a bank. With `purge=true` its accounts and movements are removed too."""
    service.disconnect(session, provider, cipher, user, connection_id, purge=purge, now=now)
    return Response(status_code=status.HTTP_204_NO_CONTENT)


def _psu(request: Request) -> PsuContext | None:
    """The user's IP as Fly's proxy saw it, else the first proxy hop, else the socket's peer.
    A client could forge these headers, but only for its own requests to its own bank."""
    forwarded = request.headers.get("x-forwarded-for", "").split(",")[0].strip()
    peer = request.client.host if request.client else ""
    ip = request.headers.get("fly-client-ip") or forwarded or peer
    user_agent = request.headers.get("user-agent")
    return PsuContext(ip=ip, user_agent=user_agent) if ip and user_agent else None


def _connection_out(connection: Connection, now: dt.datetime) -> ConnectionOut:
    return ConnectionOut(
        id=connection.id,
        institution=connection.institution,
        country=connection.country,
        status=connection.status,
        consent=consent_status(connection.expires_at, now) if connection.expires_at else None,
        expires_at=connection.expires_at,
        last_synced_at=connection.last_synced_at,
    )


def sync_run_out(run: SyncRun) -> SyncRunOut:
    return SyncRunOut(
        outcome=run.outcome,
        block=run.block,
        date_from=run.date_from,
        new_movements=run.new_movements,
        updated_movements=run.updated_movements,
        removed_movements=run.removed_movements,
        skipped_rows=run.skipped_rows,
        error=run.error,
    )
