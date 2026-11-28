"""Service and provider errors → HTTP responses. Only here do errors become status codes."""

import logging

from fastapi import FastAPI, Request, status
from fastapi.responses import JSONResponse

from spiccioli.crypto import MissingEncryptionKeyError
from spiccioli.providers.base import ProviderError, RateLimitedError
from spiccioli.services.errors import (
    AuthorizationFailedError,
    ConnectionNotActiveError,
    FileTooLargeError,
    NotAuthenticatedError,
    NotFoundError,
    UnsupportedFileError,
)

logger = logging.getLogger(__name__)

_STATUS: list[tuple[type[Exception], int, str]] = [
    (NotAuthenticatedError, status.HTTP_401_UNAUTHORIZED, "not_authenticated"),
    (NotFoundError, status.HTTP_404_NOT_FOUND, "not_found"),
    (ConnectionNotActiveError, status.HTTP_409_CONFLICT, "connection_not_active"),
    (AuthorizationFailedError, status.HTTP_400_BAD_REQUEST, "authorization_failed"),
    (UnsupportedFileError, status.HTTP_415_UNSUPPORTED_MEDIA_TYPE, "unsupported_file"),
    (FileTooLargeError, status.HTTP_413_CONTENT_TOO_LARGE, "file_too_large"),
    (RateLimitedError, status.HTTP_429_TOO_MANY_REQUESTS, "bank_rate_limited"),
    (ProviderError, status.HTTP_502_BAD_GATEWAY, "bank_unavailable"),
    (MissingEncryptionKeyError, status.HTTP_500_INTERNAL_SERVER_ERROR, "missing_encryption_key"),
]


def register_error_handlers(app: FastAPI) -> None:
    for error_type, code, slug in _STATUS:
        app.add_exception_handler(error_type, _handler(code, slug))


def _handler(code: int, slug: str):  # type: ignore[no-untyped-def]
    # A 401 says which scheme it wants (RFC 9110).
    headers = {"WWW-Authenticate": "Bearer"} if code == status.HTTP_401_UNAUTHORIZED else None

    async def handle(request: Request, error: Exception) -> JSONResponse:
        # A server-side failure must be readable in the logs, not only by the app.
        # Messages carry codes, never data (see the provider client), so they are safe to log.
        if code >= status.HTTP_500_INTERNAL_SERVER_ERROR:
            logger.warning("%s %s → %d %s: %s", request.method, request.url.path, code, slug, error)
        return JSONResponse(
            status_code=code, content={"error": slug, "detail": str(error)}, headers=headers
        )

    return handle
