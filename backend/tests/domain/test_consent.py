from datetime import UTC, datetime, timedelta

import pytest

from spiccioli.domain.consent import ConsentStatus, consent_status

NOW = datetime(2026, 11, 21, 12, 0, tzinfo=UTC)


@pytest.mark.parametrize(
    ("expires_in", "expected"),
    [
        (timedelta(days=90), ConsentStatus.ACTIVE),
        (timedelta(days=14, seconds=1), ConsentStatus.ACTIVE),
        (timedelta(days=14), ConsentStatus.EXPIRING_SOON),
        (timedelta(hours=1), ConsentStatus.EXPIRING_SOON),
        (timedelta(0), ConsentStatus.EXPIRED),
        (timedelta(days=-3), ConsentStatus.EXPIRED),
    ],
)
def test_consent_status_from_expiry(expires_in: timedelta, expected: ConsentStatus) -> None:
    assert consent_status(NOW + expires_in, NOW) is expected
