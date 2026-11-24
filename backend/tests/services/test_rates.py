import datetime as dt
from decimal import Decimal

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from spiccioli.db.models import ExchangeRate
from spiccioli.rates.base import PublishedRates
from spiccioli.services.rates import rates_for, refresh_rates

FRIDAY = dt.date(2026, 11, 20)
MONDAY = dt.date(2026, 11, 23)
TUESDAY = dt.date(2026, 11, 24)
WEDNESDAY = dt.date(2026, 11, 25)


def _day(date: dt.date, chf: str = "0.93") -> PublishedRates:
    return PublishedRates(date, {"CHF": Decimal(chf), "TRY": Decimal("46.1")})


class FakeRateSource:
    def __init__(self, latest: PublishedRates, recent: list[PublishedRates]) -> None:
        self._latest, self._recent = latest, recent
        self.calls: list[str] = []

    def latest(self) -> PublishedRates:
        self.calls.append("latest")
        return self._latest

    def recent(self) -> list[PublishedRates]:
        self.calls.append("recent")
        return self._recent


def _stored_days(db: Session) -> list[dt.date]:
    return list(db.scalars(select(ExchangeRate.date).distinct().order_by(ExchangeRate.date)))


def test_the_first_run_stores_the_last_90_days(db: Session) -> None:
    source = FakeRateSource(_day(MONDAY), [_day(FRIDAY), _day(MONDAY)])

    assert refresh_rates(db, source, MONDAY) == 2
    assert _stored_days(db) == [FRIDAY, MONDAY]


def test_the_next_business_day_needs_only_the_daily_file(db: Session) -> None:
    refresh_rates(db, FakeRateSource(_day(FRIDAY), [_day(FRIDAY)]), FRIDAY)
    source = FakeRateSource(_day(MONDAY), [])

    assert refresh_rates(db, source, MONDAY) == 1
    assert source.calls == ["latest"]
    assert _stored_days(db) == [FRIDAY, MONDAY]


def test_a_missed_business_day_downloads_the_history_again(db: Session) -> None:
    refresh_rates(db, FakeRateSource(_day(MONDAY), [_day(MONDAY)]), MONDAY)
    source = FakeRateSource(_day(WEDNESDAY), [_day(MONDAY), _day(TUESDAY), _day(WEDNESDAY)])

    assert refresh_rates(db, source, WEDNESDAY) == 2
    assert _stored_days(db) == [MONDAY, TUESDAY, WEDNESDAY]


def test_refreshing_again_changes_nothing(db: Session) -> None:
    source = FakeRateSource(_day(TUESDAY), [_day(MONDAY), _day(TUESDAY)])
    refresh_rates(db, source, TUESDAY)
    count = db.scalar(select(func.count()).select_from(ExchangeRate))

    assert refresh_rates(db, source, WEDNESDAY) == 0  # Wednesday's not published yet
    assert refresh_rates(db, source, TUESDAY) == 0
    assert db.scalar(select(func.count()).select_from(ExchangeRate)) == count


def test_a_stored_rate_is_never_rewritten(db: Session) -> None:
    refresh_rates(db, FakeRateSource(_day(MONDAY, "0.93"), [_day(MONDAY, "0.93")]), MONDAY)
    refresh_rates(
        db, FakeRateSource(_day(TUESDAY), [_day(MONDAY, "0.99")]), TUESDAY + dt.timedelta(1)
    )

    assert db.get_one(ExchangeRate, (MONDAY, "CHF")).per_eur == Decimal("0.93")


def test_rates_for_loads_the_days_an_import_can_use(db: Session) -> None:
    week_before = FRIDAY - dt.timedelta(days=7)
    refresh_rates(
        db, FakeRateSource(_day(MONDAY), [_day(week_before), _day(FRIDAY), _day(MONDAY)]), MONDAY
    )

    rates = rates_for(db, {"CHF", "EUR"}, MONDAY - dt.timedelta(days=1), MONDAY)

    assert rates.per_eur("CHF", MONDAY - dt.timedelta(days=1)) == Decimal("0.93")  # Friday's
    assert rates.per_eur("EUR", MONDAY) == 1
