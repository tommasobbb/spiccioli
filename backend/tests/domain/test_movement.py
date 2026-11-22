"""Rule 1: the splits of a movement always add up to its amount. Transfers name one account."""

from uuid import UUID, uuid7

import pytest

from spiccioli.domain.errors import CurrencyMismatchError, SplitsDoNotAddUpError
from spiccioli.domain.money import Money
from spiccioli.domain.movement import (
    SplitKind,
    TransferProblem,
    check_splits_add_up,
    check_transfer_accounts,
)


def eur(amount: str) -> Money:
    return Money.parse(amount, "EUR")


def test_splits_that_add_up_are_accepted() -> None:
    check_splits_add_up(eur("-202.00"), [eur("-200"), eur("-2.0000")])


def test_splits_that_do_not_add_up_are_refused() -> None:
    with pytest.raises(SplitsDoNotAddUpError):
        check_splits_add_up(eur("-100.00"), [eur("-25.00"), eur("-70.00")])


def test_a_movement_without_splits_is_refused() -> None:
    with pytest.raises(SplitsDoNotAddUpError):
        check_splits_add_up(eur("-1.20"), [])


def test_splits_in_another_currency_are_refused() -> None:
    with pytest.raises(SplitsDoNotAddUpError):
        check_splits_add_up(eur("-5.00"), [Money.parse("-5.00", "USD")])


def test_splits_in_mixed_currencies_are_refused() -> None:
    with pytest.raises(CurrencyMismatchError):
        check_splits_add_up(eur("-10.00"), [eur("-5.00"), Money.parse("-5.00", "USD")])


CARD, CASH, SATISPAY = uuid7(), uuid7(), uuid7()


def test_a_withdrawal_moves_money_to_one_account_and_pays_a_fee() -> None:
    # Case 2: 202 € = 200 € to cash + 2 € fee.
    splits = [(SplitKind.TRANSFER, CASH), (SplitKind.EXPENSE, None)]
    assert check_transfer_accounts(CARD, splits) is None


def test_a_transfer_may_leave_its_account_unsaid() -> None:
    assert check_transfer_accounts(CARD, [(SplitKind.TRANSFER, None)]) is None


@pytest.mark.parametrize(
    ("splits", "problem"),
    [
        ([(SplitKind.EXPENSE, CASH)], TransferProblem.NOT_A_TRANSFER),
        ([(None, CASH)], TransferProblem.NOT_A_TRANSFER),
        ([(SplitKind.TRANSFER, CARD)], TransferProblem.SAME_ACCOUNT),
        (
            [(SplitKind.TRANSFER, CASH), (SplitKind.TRANSFER, SATISPAY)],
            TransferProblem.MORE_THAN_ONE,
        ),
    ],
)
def test_wrong_transfer_accounts_are_refused(
    splits: list[tuple[SplitKind | None, UUID | None]], problem: TransferProblem
) -> None:
    assert check_transfer_accounts(CARD, splits) is problem
