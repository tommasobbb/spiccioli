from datetime import UTC, date, datetime, timedelta

from spiccioli.domain.consent import ConsentStatus
from spiccioli.domain.sync_policy import SyncBlock, SyncTrigger, fetch_from, sync_block

NOW = datetime(2026, 11, 21, 12, 0, tzinfo=UTC)


def hours_ago(*hours: float) -> list[datetime]:
    return [NOW - timedelta(hours=h) for h in hours]


def test_expired_consent_blocks_every_sync() -> None:
    for trigger in SyncTrigger:
        assert sync_block(trigger, ConsentStatus.EXPIRED, [], NOW) is SyncBlock.CONSENT_EXPIRED


def test_four_fetches_in_24_hours_block_manual_syncs_too() -> None:
    fetches = hours_ago(1, 5, 10, 20)

    assert sync_block(SyncTrigger.MANUAL, ConsentStatus.ACTIVE, fetches, NOW) is (
        SyncBlock.DAILY_LIMIT_REACHED
    )


def test_fetches_older_than_a_day_do_not_count() -> None:
    fetches = hours_ago(25, 30, 40, 47)

    assert sync_block(SyncTrigger.SCHEDULED, ConsentStatus.ACTIVE, fetches, NOW) is None


def test_scheduled_sync_waits_six_hours_but_manual_does_not() -> None:
    fetches = hours_ago(2)

    assert sync_block(SyncTrigger.SCHEDULED, ConsentStatus.ACTIVE, fetches, NOW) is (
        SyncBlock.TOO_SOON
    )
    assert sync_block(SyncTrigger.MANUAL, ConsentStatus.ACTIVE, fetches, NOW) is None


def test_expiring_soon_consent_still_syncs() -> None:
    assert sync_block(SyncTrigger.SCHEDULED, ConsentStatus.EXPIRING_SOON, [], NOW) is None


def test_first_sync_fetches_only_the_initial_days() -> None:
    assert fetch_from(date(2026, 11, 21), None, initial_history_days=7) == date(2026, 11, 14)


def test_later_syncs_overlap_a_week() -> None:
    assert fetch_from(date(2026, 11, 21), date(2026, 11, 20), initial_history_days=7) == date(
        2026, 11, 13
    )
