"""The European Central Bank's reference rates, from its public XML files.

The ECB publishes one set of rates per TARGET business day, around 16:00 CET, as units of each
currency per euro. `eurofxref-daily.xml` holds the newest day, `eurofxref-hist-90d.xml` the last
90 days. No key, no account.
"""

import datetime as dt
from decimal import Decimal, InvalidOperation
from xml.etree import ElementTree

import httpx

from spiccioli.rates.base import PublishedRates, RateSourceError

BASE_URL = "https://www.ecb.europa.eu/stats/eurofxref/"
TIMEOUT = httpx.Timeout(20.0, connect=10.0)
_CUBE = "{http://www.ecb.int/vocabulary/2002-08-01/eurofxref}Cube"


class EcbRateSource:
    def __init__(self, *, transport: httpx.BaseTransport | None = None) -> None:
        self._http = httpx.Client(base_url=BASE_URL, transport=transport, timeout=TIMEOUT)

    def latest(self) -> PublishedRates:
        days = self._get("eurofxref-daily.xml")
        if not days:
            raise RateSourceError("the ECB daily file has no rates")
        return max(days, key=lambda day: day.date)

    def recent(self) -> list[PublishedRates]:
        return self._get("eurofxref-hist-90d.xml")

    def _get(self, path: str) -> list[PublishedRates]:
        try:
            response = self._http.get(path)
        except httpx.HTTPError as error:
            raise RateSourceError("the ECB could not be reached") from error
        if response.is_error:
            raise RateSourceError(f"the ECB answered {response.status_code}")
        return parse_ecb_xml(response.content)


def parse_ecb_xml(content: bytes) -> list[PublishedRates]:
    """Every day in an ECB rates file: `<Cube time="…"><Cube currency="…" rate="…"/>…</Cube>`."""
    try:
        root = ElementTree.fromstring(content)
        return [
            PublishedRates(
                date=dt.date.fromisoformat(day.attrib["time"]),
                per_eur={rate.attrib["currency"]: Decimal(rate.attrib["rate"]) for rate in day},
            )
            for day in root.iter(_CUBE)
            if "time" in day.attrib
        ]
    except (ElementTree.ParseError, KeyError, ValueError, InvalidOperation) as error:
        raise RateSourceError("the ECB file is not in the expected format") from error
