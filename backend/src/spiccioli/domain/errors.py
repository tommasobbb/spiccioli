"""Domain errors. The API layer translates them into HTTP responses."""


class DomainError(Exception):
    """Base class for errors raised by domain rules."""


class InvalidCurrencyError(DomainError):
    def __init__(self, currency: str) -> None:
        super().__init__(f"invalid ISO 4217 currency code: {currency!r}")


class CurrencyMismatchError(DomainError):
    def __init__(self, left: str, right: str) -> None:
        super().__init__(f"cannot combine amounts in {left} and {right}")


class SplitsDoNotAddUpError(DomainError):
    """Rule 1: the splits of a movement always add up to its amount."""
