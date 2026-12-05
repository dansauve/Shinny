from datetime import date

import pytest

from shinnyfeed.dates import infer_year, iso, parse_date_range, parse_stamp

DEC1 = date(2026, 12, 1)


@pytest.mark.parametrize(
    ("text", "today", "expected"),
    [
        ("Inspected: Wednesday March 25, 4:27 PM", DEC1, "2026-03-25T16:27:00-04:00"),
        ("Last update: Thursday March 26, 7:41 AM", DEC1, "2026-03-26T07:41:00-04:00"),
        ("Inspection: mercredi 25 mars, 4 h 27  PM", DEC1, "2026-03-25T16:27:00-04:00"),
        ("Mis à jour le 4\xa0mars à 14\xa0h\xa049", DEC1, "2026-03-04T14:49:00-05:00"),
        ("Mis à jour le 1er décembre à 9 h 05", DEC1, "2026-12-01T09:05:00-05:00"),
        # Year boundary: seen on Jan 2, "December 31" is last year
        (
            "Inspected: Thursday December 31, 11:00 PM",
            date(2027, 1, 2),
            "2026-12-31T23:00:00-05:00",
        ),
        # DST: Nov 1, 2026 is still EDT at 1 AM... and EST later; March 8, 2027 is EDT
        ("Inspected: Saturday October 31, 9:00 PM", DEC1, "2026-10-31T21:00:00-04:00"),
        ("Inspected: Monday November 2, 9:00 AM", DEC1, "2026-11-02T09:00:00-05:00"),
    ],
)
def test_parse_stamp(text, today, expected):
    assert iso(parse_stamp(text, today)) == expected


def test_stamp_never_in_the_future():
    assert infer_year(12, 2, DEC1) == date(2025, 12, 2)
    assert infer_year(12, 1, DEC1) == date(2026, 12, 1)


def test_weekday_disambiguates_year():
    # Feb 29 only exists in 2024 among recent years
    assert infer_year(2, 29, DEC1) == date(2024, 2, 29)


def test_unparseable_stamp_returns_none():
    assert parse_stamp("Last update: soon", DEC1) is None


@pytest.mark.parametrize("today", [date(2026, 12, 1), date(2026, 12, 26), date(2027, 1, 2)])
def test_week_ranges_cross_new_year(today):
    """Beaconsfield's Dec 28 week ends in January, and January's first week is next year,
    whether the page is read early in December or on Jan 2."""
    assert parse_date_range("Arena schedule from December 28 to January 3", today) == (
        date(2026, 12, 28),
        date(2027, 1, 3),
    )
    assert parse_date_range("from January 4 to 10", today) == (date(2027, 1, 4), date(2027, 1, 10))
