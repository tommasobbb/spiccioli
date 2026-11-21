"""Importers: provider-specific raw rows → `BankRow`. Pure functions, one module per source."""


class MalformedRowError(ValueError):
    """A raw row cannot be read. Messages never contain amounts, names or ids."""
