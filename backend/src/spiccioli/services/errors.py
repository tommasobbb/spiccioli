"""Errors raised by services. The API layer maps them to HTTP responses."""


class ServiceError(Exception):
    pass


class NotFoundError(ServiceError):
    pass


class ConnectionNotActiveError(ServiceError):
    pass


class AuthorizationFailedError(ServiceError):
    pass


class UnsupportedFileError(ServiceError):
    """An imported file is not one we can read. The message never contains its content."""


class FileTooLargeError(ServiceError):
    pass


class NotAuthenticatedError(ServiceError):
    """No device token, or one that is unknown or revoked. The message never contains it."""
