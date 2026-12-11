"""Kirkland arena: rules from config/rules.yaml, checked against the page saved from Safari.

Cloudflare challenged scripts when this was written, so the page is a hand-saved fixture
(feed/fixtures/2026-12-02/kirkland-arena/page.html) and the rules carry the schedule.
"""

from datetime import date
from pathlib import Path

from shinnyfeed.sources import rules, schedules
from shinnyfeed.sources.base import Context

PAGE = Path(__file__).resolve().parents[1] / "fixtures/2026-12-02/kirkland-arena/page.html"
SET = "kirkland-arena-rule"


def html():
    return PAGE.read_text(encoding="utf-8", errors="replace")


def sessions(today, days=14):
    return [(s.start[:16], s.end[11:16], s.title) for s in rules.expand(SET, today, days).sessions]


def test_watched_text_matches_saved_page():
    spec = rules.rule_sets()[SET]
    assert rules.watch_hash(html(), spec["watch"]) == spec["watch"]["sha"]
    text = rules.watched_text(html(), spec["watch"]["from"], spec["watch"]["to"])
    for line in [
        "TUESDAYS and THURSDAYS, from 12 to 1:20 p.m.",
        "SATURDAYS, from 7 to 8:15 p.m.",
        "SUNDAYS, from 2 to 3:45 p.m.",
        "MONDAYS and WEDNESDAYS, from 11:45 a.m. to 12:45 p.m.",
        "Exceptions: September 22, October 22 and November 3",
        "Exception: October 24",
        "Exceptions: February 15, March 1, 3 and 29",
    ]:
        assert line in text


def test_regular_week():
    got = sessions(date(2026, 12, 7), 6)
    assert got == [
        ("2026-12-07T11:45", "12:45", "Adult Shinny (18+)"),
        ("2026-12-08T12:00", "13:20", "Adult & Tots Skate"),
        ("2026-12-09T11:45", "12:45", "Adult Shinny (18+)"),
        ("2026-12-10T12:00", "13:20", "Adult & Tots Skate"),
        ("2026-12-12T19:00", "20:15", "Public Skate"),
        ("2026-12-13T14:00", "15:45", "Public Skate"),
    ]
    shinny = rules.expand(SET, date(2026, 12, 7), 0).sessions[0]
    assert shinny.registration and shinny.age_min == 18 and shinny.activity == "shinny"
    assert shinny.registration_url == "https://mon.accescite.net/66102/en-ca/"
    skate = rules.expand(SET, date(2026, 12, 8), 0).sessions[0]
    assert not skate.registration and skate.registration_url is None


def test_exceptions_and_session_ends():
    starts = {s[0][:10] for s in sessions(date(2026, 9, 1), 120)}
    for skipped in [
        "2026-09-07",
        "2026-10-12",
        "2026-09-22",
        "2026-10-22",
        "2026-11-03",
        "2026-10-24",
    ]:
        assert skipped not in starts
    after_fall = sessions(date(2026, 12, 18), 18)
    assert [s[0][:10] for s in after_fall] == ["2026-12-19", "2026-12-20", "2027-01-05"]
    assert after_fall[1][2] == "Holiday Skate"  # the only session between Dec 20 and Jan 4
    winter = {s[0][:10] for s in sessions(date(2027, 1, 4), 6)}
    assert winter == {"2027-01-05", "2027-01-06", "2027-01-07", "2027-01-09", "2027-01-10"}


def test_school_holiday_specials():
    feb15 = [s for s in sessions(date(2027, 2, 15), 0)]
    assert feb15 == [
        ("2027-02-15T12:00", "13:45", "Public Skate"),
        ("2027-02-15T14:00", "14:50", "Ringette (6–17)"),
        ("2027-02-15T15:00", "15:50", "Shinny (8–17)"),
    ]  # and no Adult Shinny that Monday (exception)
    nov13 = [s[2] for s in sessions(date(2026, 11, 13), 0)]
    assert nov13 == ["Ringette (6–17)", "Shinny (8–17)", "Public Skate"]


def test_dst_offsets():
    assert rules.expand(SET, date(2027, 3, 13), 0).sessions[0].start == "2027-03-13T19:00:00-05:00"
    assert rules.expand(SET, date(2027, 3, 14), 0).sessions[0].start == "2027-03-14T14:00:00-04:00"


def test_publishes_without_the_page(catalogue):
    src = next(s for s in schedules.SCHEDULE_SOURCES if s.id == SET)
    ctx = Context(date(2026, 12, 7), "x", catalogue)
    doc = src.read(schedules.Input(html="", page_url="u"), ctx)
    result = src.expand(doc, ctx)
    assert len(result.sessions) == 12  # Dec 7 to 19 regular, plus the Dec 20 holiday skate
    assert any("could not be fetched" in w for w in result.warnings)
    doc = src.read(schedules.Input(html=html(), page_url="u"), ctx)
    assert src.expand(doc, ctx).warnings == []  # page read and unchanged


def test_holiday_skate_event():
    got = rules.expand(SET, date(2026, 12, 20), 0).sessions
    assert [(s.start, s.end, s.title, s.activity) for s in got] == [
        ("2026-12-20T14:00:00-05:00", "2026-12-20T15:45:00-05:00", "Holiday Skate", "public_skate")
    ]
    assert "non-perishable" in got[0].raw_label
