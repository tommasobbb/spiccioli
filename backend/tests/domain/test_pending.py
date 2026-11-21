from datetime import UTC, date, datetime, timedelta
from uuid import uuid7

from spiccioli.domain.money import Money
from spiccioli.domain.pending import PendingMovement, is_stale, match_pending
from tests.domain.factories import row


def pending(amount: str = "-5.00", on: date = date(2026, 11, 18)) -> PendingMovement:
    return PendingMovement(id=uuid7(), amount=Money.parse(amount, "EUR"), date=on)


def test_single_candidate_with_same_amount_and_close_date_matches() -> None:
    candidate = pending()

    assert match_pending(row(on=date(2026, 11, 20)), [candidate, pending("-7.00")]) == (
        candidate.id
    )


def test_two_candidates_are_ambiguous() -> None:
    assert match_pending(row(), [pending(), pending()]) is None


def test_different_amount_does_not_match() -> None:
    assert match_pending(row("-5.50"), [pending("-5.00")]) is None


def test_far_dates_do_not_match() -> None:
    assert match_pending(row(on=date(2026, 11, 30)), [pending(on=date(2026, 11, 18))]) is None


def test_pending_row_is_stale_after_a_few_days_unseen() -> None:
    now = datetime(2026, 11, 21, tzinfo=UTC)

    assert not is_stale(now - timedelta(days=2), now)
    assert is_stale(now - timedelta(days=5), now)
