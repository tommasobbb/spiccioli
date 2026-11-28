"""When a bank sync may run, and which dates it fetches.

PSD2 lets an aggregator read an account at most 4 times a day without the user (the PSU)
present. Pull to refresh sends the headers that say the user is present (IP, User-Agent):
those fetches don't count, and only a 1 minute gap stops a burst of refreshes. Scheduled and
initial syncs run without the user: at most 4 a day, scheduled ones 6 hours apart. A bank that
refuses the headers gets the fetch without them, and then it counts.
"""

from collections.abc import Iterable
from dataclasses import dataclass
from datetime import date, datetime, timedelta
from enum import StrEnum

from spiccioli.domain.consent import ConsentStatus

DAILY_FETCH_LIMIT = 4
SCHEDULED_INTERVAL = timedelta(hours=6)
USER_PRESENT_INTERVAL = timedelta(minutes=1)  # anti-spam for pull to refresh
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


@dataclass(frozen=True, slots=True)
class Fetch:
    """A past sync that read the bank."""

    at: datetime
    user_present: bool


def sync_block(
    trigger: SyncTrigger,
    consent: ConsentStatus,
    recent_fetches: Iterable[Fetch],
    now: datetime,
    *,
    user_present: bool = False,
) -> SyncBlock | None:
    """Why a sync may not run now, or None if it may."""
    if consent is ConsentStatus.EXPIRED:
        return SyncBlock.CONSENT_EXPIRED
    last_day = [f for f in recent_fetches if now - f.at < timedelta(days=1)]
    if user_present:
        if any(now - f.at < USER_PRESENT_INTERVAL for f in last_day):
            return SyncBlock.TOO_SOON
        return None
    unattended = [f.at for f in last_day if not f.user_present]
    if len(unattended) >= DAILY_FETCH_LIMIT:
        return SyncBlock.DAILY_LIMIT_REACHED
    if (
        trigger is SyncTrigger.SCHEDULED
        and unattended
        and now - max(unattended) < SCHEDULED_INTERVAL
    ):
        return SyncBlock.TOO_SOON
    return None


def fetch_from(today: date, last_synced_on: date | None, initial_history_days: int) -> date:
    """First day to fetch. Whole days only, so the fingerprint counter stays correct."""
    if last_synced_on is None:
        return today - timedelta(days=initial_history_days)
    return last_synced_on - timedelta(days=OVERLAP_DAYS)
