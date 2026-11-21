"""Fingerprint of a bank row: the fallback identity when the provider sends no id.

Built from account, payment date, amount, normalized description, status and a
counter for identical rows on the same day (two identical coffees are two rows).
The counter is only correct when a fetch contains whole days: sync windows are
expressed in dates, never in times.
"""

import hashlib
import re
from collections import Counter
from collections.abc import Sequence

from spiccioli.domain.bank_row import BankRow

_SEPARATOR = "\x1f"  # cannot appear in the fields, so concatenations cannot collide
_WHITESPACE = re.compile(r"\s+")


def normalize_description(text: str) -> str:
    return _WHITESPACE.sub(" ", text).strip().casefold()


def fingerprint(account_key: str, row: BankRow, occurrence: int) -> str:
    parts = (
        account_key,
        row.date.isoformat(),
        format(row.amount.amount.normalize(), "f"),  # "-5.0" == "-5.00"
        row.amount.currency,
        normalize_description(row.description),
        row.status.value,
        str(occurrence),
    )
    return hashlib.sha256(_SEPARATOR.join(parts).encode()).hexdigest()


def fingerprints(account_key: str, rows: Sequence[BankRow]) -> list[str]:
    """Fingerprint every row of one fetch, numbering identical rows 1, 2, 3..."""
    seen: Counter[tuple[object, ...]] = Counter()
    result = []
    for row in rows:
        identity = (
            row.date,
            row.amount,
            normalize_description(row.description),
            row.status,
        )
        seen[identity] += 1
        result.append(fingerprint(account_key, row, seen[identity]))
    return result
