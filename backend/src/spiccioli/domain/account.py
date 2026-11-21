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
