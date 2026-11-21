from datetime import date

from spiccioli.domain.bank_row import RowStatus
from spiccioli.domain.fingerprint import fingerprint, fingerprints, normalize_description
from tests.domain.factories import row

ACCOUNT = "account-1"


def test_description_normalization_ignores_case_and_spacing() -> None:
    assert normalize_description("  POS 1234   ESSELUNGA\tMI ") == "pos 1234 esselunga mi"


def test_same_row_same_fingerprint() -> None:
    assert fingerprint(ACCOUNT, row(), 1) == fingerprint(ACCOUNT, row(), 1)


def test_two_identical_coffees_on_the_same_day_are_two_rows() -> None:
    first, second = fingerprints(ACCOUNT, [row(), row()])

    assert first != second


def test_identical_rows_get_the_same_fingerprints_in_a_later_fetch() -> None:
    earlier = fingerprints(ACCOUNT, [row(), row(), row("-3.00")])
    later = fingerprints(ACCOUNT, [row("-3.00"), row(), row(), row("-9.99")])

    assert set(earlier) <= set(later)


def test_status_is_part_of_the_fingerprint() -> None:
    pending = row(status=RowStatus.PENDING)
    booked = row(status=RowStatus.BOOKED)

    assert fingerprint(ACCOUNT, pending, 1) != fingerprint(ACCOUNT, booked, 1)


def test_account_date_and_amount_are_part_of_the_fingerprint() -> None:
    base = fingerprint(ACCOUNT, row(), 1)

    assert fingerprint("account-2", row(), 1) != base
    assert fingerprint(ACCOUNT, row(on=date(2026, 11, 21)), 1) != base
    assert fingerprint(ACCOUNT, row("-5.01"), 1) != base


def test_trailing_zeros_do_not_change_the_fingerprint() -> None:
    assert fingerprint(ACCOUNT, row("-5.0"), 1) == fingerprint(ACCOUNT, row("-5.00"), 1)
