"""Service and provider errors → HTTP responses. Only here do errors become status codes."""

from fastapi import FastAPI, Request, status
from fastapi.responses import JSONResponse

from spiccioli.crypto import MissingEncryptionKeyError
from spiccioli.providers.base import ProviderError, RateLimitedError
from spiccioli.services.errors import (
    AuthorizationFailedError,
    ConnectionNotActiveError,
    FileTooLargeError,
    NotFoundError,
    UnsupportedFileError,
)

_STATUS: list[tuple[type[Exception], int, str]] = [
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
    async def handle(request: Request, error: Exception) -> JSONResponse:
        return JSONResponse(status_code=code, content={"error": slug, "detail": str(error)})

    return handle
