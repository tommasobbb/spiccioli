"""When a bank sync may run, and which dates it fetches.

PSD2 lets an aggregator read an account at most 4 times a day without the user
present. We don't send the headers that prove the user is present, so every fetch
counts, manual ones included.
"""

from collections.abc import Iterable
from datetime import date, datetime, timedelta
from enum import StrEnum

from spiccioli.domain.consent import ConsentStatus

DAILY_FETCH_LIMIT = 4
SCHEDULED_INTERVAL = timedelta(hours=6)
OVERLAP_DAYS = 7  # banks book late: every sync re-reads the last days


class SyncTrigger(StrEnum):
    INITIAL = "initial"  # right after the user connects the bank
    MANUAL = "manual"  # pull to refresh
    SCHEDULED = "scheduled"  # background job


class SyncOutcome(StrEnum):
    SUCCESS = "success"
    BLOCKED = "blocked"  # not run: see SyncBlock
    FAILED = "failed"  # the bank call failed


class SyncBlock(StrEnum):
    CONSENT_EXPIRED = "consent_expired"
    DAILY_LIMIT_REACHED = "daily_limit_reached"
    TOO_SOON = "too_soon"


def sync_block(
    trigger: SyncTrigger,
    consent: ConsentStatus,
    recent_fetches: Iterable[datetime],
    now: datetime,
) -> SyncBlock | None:
    """Why a sync may not run now, or None if it may."""
    if consent is ConsentStatus.EXPIRED:
        return SyncBlock.CONSENT_EXPIRED
    last_day = [at for at in recent_fetches if now - at < timedelta(days=1)]
    if len(last_day) >= DAILY_FETCH_LIMIT:
        return SyncBlock.DAILY_LIMIT_REACHED
    if trigger is SyncTrigger.SCHEDULED and last_day and now - max(last_day) < SCHEDULED_INTERVAL:
        return SyncBlock.TOO_SOON
    return None


def fetch_from(today: date, last_synced_on: date | None, initial_history_days: int) -> date:
    """First day to fetch. Whole days only, so the fingerprint counter stays correct."""
    if last_synced_on is None:
        return today - timedelta(days=initial_history_days)
    return last_synced_on - timedelta(days=OVERLAP_DAYS)
