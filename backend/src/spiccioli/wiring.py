"""Composition root helpers: the only place that picks concrete implementations.

Everything else depends on the BankProvider and RateSource protocols; the API and the CLI ask here.
"""

import logging

from spiccioli.config import Settings
from spiccioli.crypto import Cipher
from spiccioli.providers.base import BankProvider
from spiccioli.providers.enable_banking import EnableBankingProvider
from spiccioli.providers.fake import FakeProvider
from spiccioli.rates.base import RateSource
from spiccioli.rates.ecb import EcbRateSource

# The fake bank "gives consent" by sending the browser straight to our callback,
# as served by `make api` (also reachable from the iOS simulator).
FAKE_CONSENT_URL = "http://localhost:8000/connections/callback"


def build_provider(settings: Settings) -> BankProvider:
    if settings.bank_provider == "enable_banking":
        return EnableBankingProvider.from_settings(settings)
    return FakeProvider.with_sample_data(FAKE_CONSENT_URL)


def build_rate_source() -> RateSource:
    return EcbRateSource()


def build_cipher(settings: Settings) -> Cipher:
    key = settings.encryption_key.get_secret_value() if settings.encryption_key else None
    return Cipher(key)


def quiet_noisy_loggers() -> None:
    # httpx logs full URLs at INFO, and bank session ids travel in URLs.
    for name in ("httpx", "httpcore"):
        logging.getLogger(name).setLevel(logging.WARNING)
