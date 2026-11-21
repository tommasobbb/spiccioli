"""Where the bank sends the browser back after consent.

Outside /v1 on purpose: the path is registered with the provider. No authentication:
the browser redirect carries no token, the unguessable `state` identifies the connection.
"""

from html import escape

from fastapi import APIRouter
from fastapi.responses import HTMLResponse

from spiccioli.api.deps import CipherDep, NowDep, ProviderDep, SessionDep, SettingsDep
from spiccioli.domain.sync_policy import SyncOutcome
from spiccioli.services.connections import complete_connection
from spiccioli.services.errors import AuthorizationFailedError, NotFoundError

router = APIRouter(tags=["connections"])


# Not in the OpenAPI contract: the browser calls it, never the app.
@router.get("/connections/callback", response_class=HTMLResponse, include_in_schema=False)
def bank_callback(
    session: SessionDep,
    provider: ProviderDep,
    cipher: CipherDep,
    settings: SettingsDep,
    now: NowDep,
    state: str = "",
    code: str | None = None,
    error: str | None = None,
) -> HTMLResponse:
    try:
        connection, run = complete_connection(
            session,
            provider,
            cipher,
            state=state,
            code=code,
            error=error,
            now=now,
            initial_history_days=settings.initial_history_days,
        )
    except NotFoundError:
        # Most often the browser reloaded this page after a successful connection: the state is
        # single-use, so a reload cannot be told apart from a stale link. Say both, calmly.
        return _page(
            "Link già usato",
            "Se hai appena collegato la banca è tutto a posto: torna nell'app. "
            "Altrimenti ricomincia il collegamento da lì.",
            status_code=400,
        )
    except AuthorizationFailedError:
        return _page("Collegamento non riuscito", "Torna nell'app e riprova.", status_code=400)

    synced = run is not None and run.outcome is SyncOutcome.SUCCESS
    detail = (
        f"{run.new_movements} movimenti importati."
        if synced and run
        else "I movimenti arriveranno a breve."
    )
    return _page(f"{connection.institution} collegata", f"{detail} Puoi chiudere questa pagina.")


def _page(title: str, message: str, *, status_code: int = 200) -> HTMLResponse:
    body = (
        "<!doctype html><html lang='it'><meta charset='utf-8'>"
        "<meta name='viewport' content='width=device-width, initial-scale=1'>"
        f"<title>{escape(title)}</title>"
        "<body style='font-family: system-ui; text-align: center; padding: 3rem 1rem'>"
        f"<h1>{escape(title)}</h1><p>{escape(message)}</p></body></html>"
    )
    return HTMLResponse(body, status_code=status_code)
