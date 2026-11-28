from datetime import UTC, date, datetime, timedelta

from spiccioli.domain.consent import ConsentStatus
from spiccioli.domain.sync_policy import Fetch, SyncBlock, SyncTrigger, fetch_from, sync_block

NOW = datetime(2026, 11, 21, 12, 0, tzinfo=UTC)


def hours_ago(*hours: float, user_present: bool = False) -> list[Fetch]:
    return [Fetch(NOW - timedelta(hours=h), user_present) for h in hours]


def test_expired_consent_blocks_every_sync() -> None:
    for trigger in SyncTrigger:
        assert sync_block(trigger, ConsentStatus.EXPIRED, [], NOW) is SyncBlock.CONSENT_EXPIRED


def test_four_unattended_fetches_in_24_hours_block_syncs_without_the_user() -> None:
    fetches = hours_ago(1, 5, 10, 20)

    for trigger in SyncTrigger:
        assert sync_block(trigger, ConsentStatus.ACTIVE, fetches, NOW) is (
            SyncBlock.DAILY_LIMIT_REACHED
        )


def test_user_present_sync_ignores_the_daily_limit() -> None:
    fetches = hours_ago(1, 5, 10, 20)

    assert (
        sync_block(SyncTrigger.MANUAL, ConsentStatus.ACTIVE, fetches, NOW, user_present=True)
        is None
    )


def test_user_present_fetches_do_not_count_toward_the_daily_limit() -> None:
    fetches = hours_ago(1, 2, 3, 4, 5, user_present=True) + hours_ago(10, 20, 23)

    assert sync_block(SyncTrigger.INITIAL, ConsentStatus.ACTIVE, fetches, NOW) is None


def test_user_present_sync_waits_a_minute_after_any_fetch() -> None:
    for user_present in (True, False):
        fetches = [Fetch(NOW - timedelta(seconds=30), user_present)]

        assert sync_block(
            SyncTrigger.MANUAL, ConsentStatus.ACTIVE, fetches, NOW, user_present=True
        ) is (SyncBlock.TOO_SOON)

    later = [Fetch(NOW - timedelta(minutes=1), user_present=True)]
    assert (
        sync_block(SyncTrigger.MANUAL, ConsentStatus.ACTIVE, later, NOW, user_present=True) is None
    )


def test_user_present_sync_still_needs_consent() -> None:
    assert (
        sync_block(SyncTrigger.MANUAL, ConsentStatus.EXPIRED, [], NOW, user_present=True)
        is SyncBlock.CONSENT_EXPIRED
    )


def test_scheduled_gap_counts_only_unattended_fetches() -> None:
    fetches = hours_ago(1, user_present=True) + hours_ago(7)

    assert sync_block(SyncTrigger.SCHEDULED, ConsentStatus.ACTIVE, fetches, NOW) is None


def test_fetches_older_than_a_day_do_not_count() -> None:
    fetches = hours_ago(25, 30, 40, 47)

    assert sync_block(SyncTrigger.SCHEDULED, ConsentStatus.ACTIVE, fetches, NOW) is None


def test_scheduled_sync_waits_six_hours_but_manual_without_the_user_does_not() -> None:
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
