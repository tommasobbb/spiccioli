"""Exchange rates: keep the ECB's in the database, load them for an import.

Rates are facts, the same for every user: the server downloads them (decision log, "Valute
estere") and every movement keeps the value it had in the base currency when it was born.
"""

import datetime as dt
from collections.abc import Collection, Sequence

from sqlalchemy import func, select
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.orm import Session

from spiccioli.db.models import ExchangeRate
from spiccioli.domain.rates import EUR, MAX_RATE_AGE, Rates, skips_business_days
from spiccioli.rates.base import PublishedRates, RateSource


def refresh_rates(session: Session, source: RateSource, today: dt.date) -> int:
    """Download the days we do not have yet and store them. Returns how many days were new.

    Idempotent: one small file when only the newest day is missing, the last 90 days on the
    first run or after a gap. Raises RateSourceError when the source fails."""
    last_stored = session.scalar(select(func.max(ExchangeRate.date)))
    if last_stored is not None and last_stored >= today:
        return 0
    newest = source.latest()
    if last_stored is not None and newest.date <= last_stored:
        return 0
    if last_stored is not None and not skips_business_days(last_stored, newest.date):
        return _store(session, [newest])
    return _store(session, source.recent())


def has_rates(session: Session, currency: str) -> bool:
    """Whether the ECB publishes `currency`, as far as the stored days tell."""
    if currency == EUR:
        return True
    published = select(ExchangeRate.date).where(ExchangeRate.currency == currency).exists()
    return session.scalar(select(published)) is True


def rates_for(
    session: Session, currencies: Collection[str], date_from: dt.date, date_to: dt.date
) -> Rates:
    """The rates an import of rows from `date_from` to `date_to` can use, in one query."""
    wanted = set(currencies) - {EUR}
    if not wanted:
        return Rates()
    rows = session.execute(
        select(ExchangeRate.date, ExchangeRate.currency, ExchangeRate.per_eur).where(
            ExchangeRate.currency.in_(wanted),
            ExchangeRate.date >= date_from - MAX_RATE_AGE,
            ExchangeRate.date <= date_to,
        )
    )
    return Rates((day, currency, per_eur) for day, currency, per_eur in rows)


def _store(session: Session, days: Sequence[PublishedRates]) -> int:
    values = [
        {"date": day.date, "currency": currency, "per_eur": per_eur}
        for day in days
        for currency, per_eur in day.per_eur.items()
    ]
    if not values:
        return 0
    stored = session.scalars(
        insert(ExchangeRate).values(values).on_conflict_do_nothing().returning(ExchangeRate.date)
    )
    return len(set(stored))
