"""Accounts: where money lives, and how their movements arrive."""

from enum import StrEnum


class AccountType(StrEnum):
    CURRENT = "current"
    CARD = "card"
    SAVINGS = "savings"
    WALLET = "wallet"  # e.g. PayPal
    CASH = "cash"
    SATISPAY = "satispay"
    MEAL_VOUCHERS = "meal_vouchers"
    DEPOSIT = "deposit"
    INVESTMENTS = "investments"
    OTHER = "other"


class Feed(StrEnum):
    BANK = "bank"  # a bank connection
    CSV = "csv"  # files shared by the user (Satispay)
    MANUAL = "manual"  # typed by the user (cash)


class BalanceType(StrEnum):
    BOOKED = "booked"  # contabile
    AVAILABLE = "available"  # disponibile


class ConnectionStatus(StrEnum):
    PENDING = "pending"  # waiting for the user to authorize at the bank
    ACTIVE = "active"
    REVOKED = "revoked"  # the bank rejected the session: needs re-authorization
    DISCONNECTED = "disconnected"  # removed by the user


class DefaultAccount(StrEnum):
    """Accounts the server creates on its own, by key. Devices translate the name from the key."""

    CASH = "cash"  # always there, so it can receive cash refunds even if cash is not tracked
    SATISPAY = "satispay"  # at the first Satispay import
    SATISPAY_MEAL_VOUCHERS = "satispay_meal_vouchers"  # at the first import with meal vouchers


# The type and feed of each account the server creates.
DEFAULT_ACCOUNTS: dict[DefaultAccount, tuple[AccountType, Feed]] = {
    DefaultAccount.CASH: (AccountType.CASH, Feed.MANUAL),
    DefaultAccount.SATISPAY: (AccountType.SATISPAY, Feed.CSV),
    DefaultAccount.SATISPAY_MEAL_VOUCHERS: (AccountType.MEAL_VOUCHERS, Feed.CSV),
}


# What a manual account can be: the user types its movements. Bank and CSV accounts are created
# by the server when a bank is linked or a file is imported.
MANUAL_ACCOUNT_TYPES = frozenset(
    {
        AccountType.CASH,
        AccountType.MEAL_VOUCHERS,
        AccountType.DEPOSIT,
        AccountType.INVESTMENTS,
        AccountType.WALLET,
        AccountType.OTHER,
    }
)
