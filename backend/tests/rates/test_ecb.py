"""The ECB source against fixed XML files shaped like the real ones (values made up)."""

import datetime as dt
from decimal import Decimal

import httpx
import pytest

from spiccioli.rates.base import RateSourceError
from spiccioli.rates.ecb import EcbRateSource, parse_ecb_xml

ENVELOPE = """<?xml version="1.0" encoding="UTF-8"?>
<gesmes:Envelope xmlns:gesmes="http://www.gesmes.org/xml/2002-08-01"
    xmlns="http://www.ecb.int/vocabulary/2002-08-01/eurofxref">
  <gesmes:subject>Reference rates</gesmes:subject>
  <gesmes:Sender><gesmes:name>European Central Bank</gesmes:name></gesmes:Sender>
  <Cube>{days}</Cube>
</gesmes:Envelope>"""

DAILY = ENVELOPE.format(
    days="""<Cube time='2026-11-24'>
      <Cube currency='USD' rate='1.0963'/><Cube currency='CHF' rate='0.9312'/>
      <Cube currency='TRY' rate='46.1200'/>
    </Cube>"""
).encode()

HISTORY = ENVELOPE.format(
    days="""<Cube time="2026-11-24"><Cube currency="CHF" rate="0.9312"/></Cube>
    <Cube time="2026-11-23"><Cube currency="CHF" rate="0.9300"/></Cube>
    <Cube time="2026-11-20"><Cube currency="CHF" rate="0.9290"/></Cube>"""
).encode()


def _source(routes: dict[str, bytes], status: int = 200) -> EcbRateSource:
    def handler(request: httpx.Request) -> httpx.Response:
        return httpx.Response(status, content=routes[request.url.path.rsplit("/", 1)[-1]])

    return EcbRateSource(transport=httpx.MockTransport(handler))


def test_the_daily_file_has_the_rates_per_euro_of_one_day() -> None:
    (day,) = parse_ecb_xml(DAILY)

    assert day.date == dt.date(2026, 11, 24)
    assert day.per_eur == {
        "USD": Decimal("1.0963"),
        "CHF": Decimal("0.9312"),
        "TRY": Decimal("46.1200"),
    }


def test_the_history_file_has_every_business_day() -> None:
    days = parse_ecb_xml(HISTORY)

    assert [day.date.day for day in days] == [24, 23, 20]
    assert days[2].per_eur == {"CHF": Decimal("0.9290")}


@pytest.mark.parametrize(
    "content",
    [b"not xml", ENVELOPE.format(days="<Cube time='24/11/2026'/>").encode()],
)
def test_an_unexpected_file_is_a_source_error(content: bytes) -> None:
    with pytest.raises(RateSourceError):
        parse_ecb_xml(content)


def test_latest_and_recent_read_their_files() -> None:
    source = _source({"eurofxref-daily.xml": DAILY, "eurofxref-hist-90d.xml": HISTORY})

    assert source.latest().date == dt.date(2026, 11, 24)
    assert len(source.recent()) == 3


def test_an_error_answer_is_a_source_error() -> None:
    with pytest.raises(RateSourceError, match="503"):
        _source({"eurofxref-daily.xml": b""}, status=503).latest()
