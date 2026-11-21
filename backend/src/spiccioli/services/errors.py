"""Errors raised by services. The API layer maps them to HTTP responses."""


class ServiceError(Exception):
    pass


class NotFoundError(ServiceError):
    pass


class ConnectionNotActiveError(ServiceError):
    pass


class AuthorizationFailedError(ServiceError):
    pass
