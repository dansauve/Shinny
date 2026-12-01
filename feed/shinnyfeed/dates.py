"""Date helpers for city pages that print dates without a year, in English or French."""

from __future__ import annotations

import re
import unicodedata
from datetime import date, datetime, time
from zoneinfo import ZoneInfo

from shinnyfeed import TIMEZONE

TZ = ZoneInfo(TIMEZONE)

MONTHS = {
    "january": 1, "february": 2, "march": 3, "april": 4, "may": 5, "june": 6, "july": 7,
    "august": 8, "september": 9, "october": 10, "november": 11, "december": 12,
    "janvier": 1, "fevrier": 2, "mars": 3, "avril": 4, "mai": 5, "juin": 6, "juillet": 7,
    "aout": 8, "septembre": 9, "octobre": 10, "novembre": 11, "decembre": 12,
}  # fmt: skip

WEEKDAYS = {
    "monday": 0, "tuesday": 1, "wednesday": 2, "thursday": 3, "friday": 4, "saturday": 5,
    "sunday": 6, "lundi": 0, "mardi": 1, "mercredi": 2, "jeudi": 3, "vendredi": 4,
    "samedi": 5, "dimanche": 6,
}  # fmt: skip


def fold(text: str) -> str:
    """Lowercase, strip accents, turn non-breaking spaces into spaces, collapse whitespace."""
    text = unicodedata.normalize("NFKD", text.replace("\xa0", " "))
    text = "".join(c for c in text if not unicodedata.combining(c))
    return re.sub(r"\s+", " ", text).strip().lower()


def infer_year(month: int, day: int, today: date, weekday: int | None = None) -> date:
    """The latest date with this month/day that is not after today.

    City status stamps are always in the past, so "March 25" seen on Dec 1, 2026 is
    March 25, 2026, and "December 31" seen on Jan 2, 2027 is Dec 31, 2026. When a
    weekday is given and the candidate year doesn't match it, try one year earlier
    (handles a stamp just after midnight on Jan 1 edge cases and Feb 29).
    """
    for year in (today.year, today.year - 1, today.year - 2):
        try:
            candidate = date(year, month, day)
        except ValueError:
            continue
        if candidate > today:
            continue
        if weekday is not None and candidate.weekday() != weekday:
            continue
        return candidate
    # weekday never matched: fall back to the plain rule
    year = today.year if date(today.year, month, min(day, 28)) <= today else today.year - 1
    return date(year, month, day)


def local(d: date, hour: int, minute: int) -> datetime:
    return datetime.combine(d, time(hour, minute), tzinfo=TZ)


def iso(dt: datetime) -> str:
    """ISO 8601 with offset, seconds precision (Toronto times keep -05:00 / -04:00)."""
    return dt.isoformat(timespec="seconds")


def iso_utc(dt: datetime) -> str:
    return dt.astimezone(ZoneInfo("UTC")).isoformat(timespec="seconds").replace("+00:00", "Z")


_EN_STAMP = re.compile(
    r"(?:(?P<wd>[a-z]+)\s+)?(?P<month>[a-z]+)\s+(?P<day>\d{1,2}),\s*"
    r"(?P<h>\d{1,2}):(?P<m>\d{2})\s*(?P<ap>am|pm)"
)
_FR_STAMP_DDO = re.compile(
    r"(?P<wd>[a-z]+)\s+(?P<day>\d{1,2})\s+(?P<month>[a-z]+),\s*(?P<h>\d{1,2})\s*h\s*(?P<m>\d{2})\s*(?P<ap>am|pm)?"
)
_FR_STAMP = re.compile(
    r"(?P<day>\d{1,2})(?:er)?\s+(?P<month>[a-z]+)\s+a\s+(?P<h>\d{1,2})\s*h\s*(?P<m>\d{2})?"
)


def _hour(h: int, ap: str | None) -> int:
    if ap == "pm" and h != 12:
        return h + 12
    if ap == "am" and h == 12:
        return 0
    return h


def parse_stamp(text: str, today: date) -> datetime | None:
    """Parse "Wednesday March 25, 4:27 PM", "mercredi 25 mars, 4 h 27 PM" or "4 mars à 14 h 49"."""
    t = fold(text)
    for rx in (_EN_STAMP, _FR_STAMP_DDO, _FR_STAMP):
        m = rx.search(t)
        if not m:
            continue
        month = MONTHS.get(m["month"])
        if month is None:
            continue
        groups = m.groupdict()
        weekday = WEEKDAYS.get(groups.get("wd") or "")
        d = infer_year(month, int(m["day"]), today, weekday)
        hour = _hour(int(m["h"]), groups.get("ap"))
        return local(d, hour, int(m["m"] or 0))
    return None


def nearest_date(month: int, day: int, today: date) -> date:
    """The date with this month/day closest to today (schedules can be past or upcoming)."""
    candidates = []
    for year in (today.year - 1, today.year, today.year + 1):
        try:
            candidates.append(date(year, month, day))
        except ValueError:
            pass
    return min(candidates, key=lambda d: abs((d - today).days))


_RANGE_EN = re.compile(r"(?:from\s+)?([a-z]+)\s+(\d{1,2})\s+to\s+(?:([a-z]+)\s+)?(\d{1,2})")


def parse_date_range(text: str, today: date) -> tuple[date, date] | None:
    """'from November 30 to December 6' -> dates; the year follows today, Dec to Jan safe."""
    m = _RANGE_EN.search(fold(text))
    if not m or m[1] not in MONTHS:
        return None
    start = nearest_date(MONTHS[m[1]], int(m[2]), today)
    end_month = MONTHS.get(m[3] or m[1])
    if end_month is None:
        return None
    end = date(start.year + (1 if end_month < start.month else 0), end_month, int(m[4]))
    return start, end
