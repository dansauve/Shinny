from datetime import date, time

import pytest

from shinnyfeed.models import ScheduleResult, Session
from shinnyfeed.sessions import Slot, build_sessions, fix_meridiem_typo, in_window, parse_range
from shinnyfeed.validate import ValidationError, check_sessions


@pytest.mark.parametrize(
    ("text", "start", "end"),
    [
        ("11:30 - 12:50", time(11, 30), time(12, 50)),
        ("6:30 - 7:50", time(6, 30), time(7, 50)),
        ("1PM – 2:20PM", time(13, 0), time(14, 20)),
        ("11AM – 12:20PM", time(11, 0), time(12, 20)),
        ("9:30 AM –10:50 AM", time(9, 30), time(10, 50)),
        ("12:30 PM –1:50 PM", time(12, 30), time(13, 50)),
        ("9 a.m. to 10:30 a.m.", time(9, 0), time(10, 30)),
        ("19 h 30 à 21 h", time(19, 30), time(21, 0)),
    ],
)
def test_parse_range(text, start, end):
    assert parse_range(text) == (start, end)


def test_meridiem_typo_fixed():
    assert fix_meridiem_typo(date(2026, 12, 30), time(9, 30), time(22, 50))[0] == time(10, 50)
    assert fix_meridiem_typo(date(2026, 12, 30), time(9, 0), time(21, 0))[0] == time(21, 0)


def test_build_sessions_times_ids_and_dst():
    slots = [
        Slot(date(2027, 3, 13), time(9, 0), time(10, 0), "PUBLIC SKATE"),
        Slot(date(2027, 3, 14), time(9, 0), time(10, 0), "PUBLIC SKATE"),  # DST began 2 AM
        Slot(date(2027, 3, 14), time(9, 0), time(10, 0), "NO PUBLIC ACTIVITY"),
    ]
    r = build_sessions(slots, "beaconsfield-arena", "src", "html")
    assert [s.start for s in r.sessions] == [
        "2027-03-13T09:00:00-05:00",
        "2027-03-14T09:00:00-04:00",
    ]
    assert len({s.id for s in r.sessions}) == 2


def test_unmatched_label_is_logged():
    r = build_sessions(
        [Slot(date(2026, 12, 2), time(9), time(10), "Zamboni rides")], "x", "s", "html"
    )
    assert r.sessions[0].activity == "other"
    assert r.unmatched_labels == ["Zamboni rides"] and "unmatched" in r.warnings[0]


def _session(start, end, **kw):
    base = dict(id="x", facility_id="f", activity="public_skate", title="Public Skate",
                raw_label="PUBLIC SKATE", age_min=None, age_max=None, start=start, end=end,
                source_id="s", method="html")  # fmt: skip
    return Session(**{**base, **kw})


@pytest.mark.parametrize(
    ("start", "end", "msg"),
    [
        ("2026-12-02T13:00:00-05:00", "2026-12-02T12:00:00-05:00", "duration"),
        ("2026-12-02T04:00:00-05:00", "2026-12-02T05:00:00-05:00", "before 6:00"),
        ("2026-12-20T13:00:00-05:00", "2026-12-20T14:00:00-05:00", "outside"),
    ],
)
def test_check_sessions_rejects(start, end, msg):
    with pytest.raises(ValidationError, match=msg):
        check_sessions(ScheduleResult(sessions=[_session(start, end)]), "2026-11-30", "2026-12-06")


def test_check_sessions_rejects_duplicates():
    s = _session("2026-12-02T13:00:00-05:00", "2026-12-02T14:00:00-05:00")
    with pytest.raises(ValidationError, match="duplicate"):
        check_sessions(ScheduleResult(sessions=[s, s]))


def test_window_keeps_today_through_fourteen_days():
    today = date(2026, 12, 1)
    assert in_window(_session("2026-12-01T09:00:00-05:00", "2026-12-01T10:00:00-05:00"), today)
    assert in_window(_session("2026-12-15T20:00:00-05:00", "2026-12-15T21:00:00-05:00"), today)
    assert not in_window(_session("2026-12-16T09:00:00-05:00", "2026-12-16T10:00:00-05:00"), today)
    assert not in_window(_session("2026-11-30T09:00:00-05:00", "2026-11-30T10:00:00-05:00"), today)
