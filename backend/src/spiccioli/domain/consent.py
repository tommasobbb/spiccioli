"""Bank consent lifecycle, derived from the expiry date (never stored)."""

from datetime import datetime, timedelta
from enum import StrEnum

CONSENT_DURATION = timedelta(days=180)
EXPIRING_SOON_WINDOW = timedelta(days=14)


class ConsentStatus(StrEnum):
    ACTIVE = "active"
    EXPIRING_SOON = "expiring_soon"
    EXPIRED = "expired"


def consent_status(expires_at: datetime, now: datetime) -> ConsentStatus:
    if now >= expires_at:
        return ConsentStatus.EXPIRED
    if expires_at - now <= EXPIRING_SOON_WINDOW:
        return ConsentStatus.EXPIRING_SOON
    return ConsentStatus.ACTIVE
