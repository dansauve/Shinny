"""Golden tests for every schedule reader, against the Dec 1 fixtures.

The tables below are transcribed from docs/SOURCES.md (read off the PDF renders by hand),
independently of the reader output frozen in tests/golden/.
"""

import json
from datetime import date
from pathlib import Path

import pytest
from conftest import DEC1, page

from shinnyfeed.pdf.grid import read_grid
from shinnyfeed.pdf.month import read_month
from shinnyfeed.pdf.weekly_list import read_week
from shinnyfeed.sources import beaconsfield
from shinnyfeed.taxonomy import classify

GOLDEN = Path(__file__).resolve().parent / "golden"
TODAY = date(2026, 12, 1)
CODE = {
    "public_skate": "SK",
    "family_hockey": "FH",
    "shinny": "SH",
    "stick_puck": "SP",
    "ringette": "RG",
}


def code(label: str) -> str:
    c = classify(label)
    if c is None:
        return "MT" if "entretien" in label.lower() else "CLOSED"
    return CODE.get(c.activity, "OT")


def hm(t):
    return t.strftime("%H:%M")


# ---------- Dorval season grid: SOURCES.md section 2 ----------

ROWS = ["09:00", "10:45", "12:30", "14:15", "16:15", "17:45", "19:30"]
SEASON = {  # column per weekday, row per time band; MT2 = maintenance merged over two rows
    0: ["MT2", None, "SP", "SK", "FH", "SP", "SH"],
    1: ["SK", "SP", "SK", "SP", "SK", "FH", "SH"],
    2: ["SK", "SP", "MT", "SK", "FH", "SK", "SH"],
    3: ["MT2", None, "SK", "SP", "FH", "SP", "SK"],
    4: ["SK", "SP", "SP", "SK", "RG", "FH", "SH"],
    5: ["FH", "SP", "SK", "SH", "FH", "SK", "SP"],
    6: ["SK", "FH", "SP", "SH", "SK", "FH", "SK"],
}


def test_dorval_season_grid_matches_sources_md():
    cells = read_grid(
        DEC1 / "dorval-conditions/season__horaire_covered_rink_winter_2026-2027-web.pdf"
    )
    got = {(c.weekday, hm(c.start)): (code(c.label), hm(c.end)) for c in cells}
    for wd, column in SEASON.items():
        for row, expected in zip(ROWS, column, strict=True):
            if expected is None:
                continue
            kind, end = got[(wd, row)]
            if expected == "MT2":
                assert (kind, end) == ("MT", "12:15")
            else:
                assert kind == expected, (wd, row)
    assert got[(2, "12:30")] == ("MT", "14:00")  # the 12 h 30 à 14 h band, not 14:12


def test_dorval_holiday_grid_matches_sources_md():
    cells = read_grid(
        DEC1 / "dorval-conditions/holiday__horaire_covered_rink_holiday2026-2027-web.pdf"
    )
    got = {(c.weekday, hm(c.start), hm(c.end)): code(c.label) for c in cells}
    expected = {
        (0, "09:00", "12:15"): "MT", (0, "12:30", "14:00"): "SP", (0, "14:15", "15:45"): "SK",
        (0, "16:15", "17:30"): "FH", (0, "17:45", "19:15"): "SP", (0, "19:30", "21:00"): "SK",
        (1, "09:00", "10:30"): "SK", (1, "10:45", "12:15"): "SP", (1, "12:30", "14:00"): "SK",
        (1, "14:15", "15:45"): "SP", (1, "16:15", "17:30"): "SK", (1, "17:45", "19:15"): "FH",
        (1, "19:30", "21:00"): "SH",
        (2, "09:00", "10:30"): "SK", (2, "10:45", "12:15"): "SP", (2, "12:30", "14:00"): "MT",
        (2, "14:15", "15:45"): "SK", (2, "16:15", "17:30"): "FH", (2, "17:45", "19:15"): "SK",
        (2, "19:30", "21:00"): "SH",
        (3, "09:00", "10:30"): "SK", (3, "10:45", "12:00"): "SP", (3, "12:30", "21:00"): "CLOSED",
        (4, "09:00", "21:00"): "CLOSED",
        (5, "09:00", "12:15"): "CLOSED", (5, "12:00", "17:00"): "SK", (5, "16:15", "21:00"): "CLOSED",
        (6, "09:00", "21:00"): "SK",
    }  # fmt: skip
    assert got == expected


# ---------- Beaconsfield ----------

BEACONSFIELD_NOV30 = [  # SOURCES.md section 4, exactly
    ("2026-11-30", "* ADULT SHINNY HOCKEY (15+)", "11:30", "12:50"),
    ("2026-11-30", "FIGURE SKATE", "13:00", "14:20"),
    ("2026-12-02", "FIGURE SKATE", "06:30", "07:50"),
    ("2026-12-02", "* ADULT SHINNY HOCKEY (15+)", "11:30", "12:50"),
    ("2026-12-02", "PUBLIC SKATE", "13:00", "14:20"),
    ("2026-12-04", "FIGURE SKATE", "07:30", "08:50"),
    ("2026-12-04", "* SHINNY HOCKEY 35+", "11:30", "12:50"),
    ("2026-12-04", "* MINI SHINNY / RINGUETTE (4-7)", "17:00", "17:50"),
    ("2026-12-04", "* JUNIOR SHINNY HOCKEY (8-14)", "18:00", "18:50"),
    ("2026-12-04", "PUBLIC SKATE", "19:00", "20:20"),
    ("2026-12-04", "* ADULT SHINNY HOCKEY (15+)", "20:30", "21:20"),
    ("2026-12-06", "PUBLIC SKATE", "14:00", "15:50"),
]


def test_beaconsfield_html_golden_week(ctx):
    r = beaconsfield.parse({"beaconsfield-schedule": page("beaconsfield-schedule")}, ctx)
    assert (r.valid_from, r.valid_to) == ("2026-11-30", "2026-12-06")
    got = [(s.start[:10], s.raw_label, s.start[11:16], s.end[11:16]) for s in r.sessions]
    assert got == BEACONSFIELD_NOV30
    assert r.warnings == []
    assert all(s.method == "html" and s.source_id == "beaconsfield-weekly-html" for s in r.sessions)


AMILIA_DEC1 = "https://app.amilia.com/store/fr/loisirs-ville-de-beaconsfield/shop/programs/137436"


def test_beaconsfield_html_sign_up_link(ctx):
    """The arena card's "* Online registration is required" link goes on its `*` sessions only."""
    r = beaconsfield.parse({"beaconsfield-schedule": page("beaconsfield-schedule")}, ctx)
    starred = [s for s in r.sessions if s.raw_label.startswith("*")]
    assert len(starred) == 6
    assert all(s.registration and s.registration_url == AMILIA_DEC1 for s in starred)
    assert all(s.registration_url is None for s in r.sessions if not s.registration)
    assert "registrationUrl" not in next(s for s in r.sessions if not s.registration).dump()
    assert next(s for s in starred).dump()["registrationUrl"] == AMILIA_DEC1


def test_beaconsfield_html_without_sign_up_link_warns(ctx):
    """No link on the card: the sessions still say sign-up is needed, and the build log says why
    there is no link to it."""
    html = page("beaconsfield-schedule").replace(AMILIA_DEC1, "/en/somewhere")
    r = beaconsfield.parse({"beaconsfield-schedule": html}, ctx)
    starred = [s for s in r.sessions if s.registration]
    assert starred and all(s.registration_url is None for s in starred)
    assert r.warnings == ["arena card has `*` sessions but no registration link"]


def test_beaconsfield_html_year_rollover(ctx):
    from shinnyfeed.dates import parse_date_range

    assert parse_date_range("Arena schedule from December 28 to January 3", date(2026, 12, 27)) == (
        date(2026, 12, 28), date(2027, 1, 3),
    )  # fmt: skip
    assert parse_date_range("Arena schedule from December 28 to January 3", date(2027, 1, 2)) == (
        date(2026, 12, 28), date(2027, 1, 3),
    )  # fmt: skip


BEACONSFIELD_DEC7 = [  # SOURCES.md section 5, exactly
    ("2026-12-07", "PATIN LIBRE | PUBLIC SKATE", "10:00", "10:50"),
    ("2026-12-07", "* HOCKEY SHINNY ADULTE (15+)", "11:30", "12:50"),
    ("2026-12-07", "PATIN ARTISTIQUE | FIGURE SKATE", "13:00", "14:20"),
    ("2026-12-09", "PATIN ARTISTIQUE | FIGURE SKATE", "06:30", "07:50"),
    ("2026-12-09", "* HOCKEY SHINNY ADULTE (15+)", "11:30", "12:50"),
    ("2026-12-09", "PATIN LIBRE | PUBLIC SKATE", "13:00", "14:20"),
    ("2026-12-11", "PATIN ARTISTIQUE | FIGURE SKATE", "07:30", "08:50"),
    ("2026-12-11", "PATIN LIBRE | PUBLIC SKATE", "10:00", "10:50"),
    ("2026-12-11", "* HOCKEY SHINNY 35+", "11:30", "12:50"),
    ("2026-12-11", "* MINI HOCKEY/RINGUETTE (4-7)", "17:00", "17:50"),
    ("2026-12-11", "* HOCKEY SHINNY JUNIOR (8-14)", "18:00", "18:50"),
    ("2026-12-11", "PATIN LIBRE | PUBLIC SKATE", "19:00", "20:20"),
    ("2026-12-11", "* HOCKEY SHINNY ADULTE (15+)", "20:30", "21:20"),
    ("2026-12-13", "PATIN ARTISTIQUE | FIGURE SKATE", "11:00", "11:50"),
    ("2026-12-13", "LES LUTINS AVENTURIERS | THE ADVENTURING ELVES", "14:00", "15:50"),
]


def test_beaconsfield_pdf_golden_week():
    w = read_week(DEC1 / "beaconsfield-schedule/next-week__44-_7DE-13DE.pdf", TODAY)
    assert (w.first, w.last, w.version) == (date(2026, 12, 7), date(2026, 12, 13), "2026/11/30")
    got = [(str(s.day), s.label, hm(s.start), hm(s.end)) for s in w.slots]
    assert got == BEACONSFIELD_DEC7


def test_beaconsfield_this_week_pdf_agrees_with_html():
    """Two independent readers of the same week (HTML table and PDF) must agree."""
    w = read_week(DEC1 / "beaconsfield-schedule/this-week__43-_30NO-6DE.pdf", TODAY)
    pdf = [(str(s.day), classify(s.label).title, hm(s.start), hm(s.end)) for s in w.slots]
    html = [(d, classify(label).title, a, b) for d, label, a, b in BEACONSFIELD_NOV30]
    assert pdf == html


# ---------- Bob-Birnie ----------


def test_bob_birnie_monthly():
    cal = read_month(DEC1 / "pointe-claire-bob-birnie/monthly__1226_Horaire_EN.pdf", TODAY)
    assert (cal.first, cal.last) == (date(2026, 12, 1), date(2026, 12, 31))
    by_day = {}
    for s in cal.slots:
        by_day.setdefault(str(s.day), []).append((hm(s.start), hm(s.end), s.label))
    assert "2026-11-29" not in by_day and "2026-11-30" not in by_day  # grey, other month
    assert "2027-01-02" not in by_day
    for closed in ("2026-12-24", "2026-12-25", "2026-12-31"):
        assert closed not in by_day
    assert by_day["2026-12-04"] == [
        ("09:00", "10:20", "Skating for 55 yearsand over"),
        ("11:00", "12:20", "PUBLIC SKATING"),
        ("19:00", "20:20", "PUBLIC SKATING"),
    ]
    assert by_day["2026-12-06"] == [("13:00", "14:20", "PUBLIC SKATING")]
    assert by_day["2026-12-27"] == [
        ("13:00", "14:20", "PUBLIC SKATING")
    ]  # last row, not the footer
    assert by_day["2026-12-21"] == [
        ("11:00", "12:20", "PUBLIC SKATING"),
        ("14:30", "15:50", "PUBLIC SKATING"),
    ]
    assert len(cal.slots) == 40


def test_bob_birnie_holiday():
    cal = read_month(
        DEC1 / "pointe-claire-bob-birnie/holiday__Holiday_Public-Activities_2627_EN.pdf", TODAY
    )
    by_day = {}
    for s in cal.slots:
        by_day.setdefault(str(s.day), []).append((hm(s.start), hm(s.end), s.label))
    assert by_day["2026-12-21"] == [
        ("08:30", "09:50", "FAMILY HOCKEY"),
        ("13:00", "14:20", "HOCKEY 12+"),
        ("13:00", "14:20", "PUBLIC FIGURE SKATING"),
    ]
    assert by_day["2027-01-02"] == [
        ("09:30", "10:50", "FAMILY HOCKEY"),
        ("12:30", "13:50", "HOCKEY 12+"),
    ]
    assert by_day["2026-12-30"][0] == (
        "09:30",
        "22:50",
        "FAMILY HOCKEY",
    )  # the PDF's typo, fixed later
    for closed in (
        "2026-12-24",
        "2026-12-25",
        "2026-12-31",
        "2027-01-01",
        "2026-12-20",
        "2026-12-27",
    ):
        assert closed not in by_day
    assert len(cal.slots) == 24


# ---------- frozen reader output ----------


@pytest.mark.parametrize(
    ("golden", "reader"),
    [
        ("dorval-season.json", "grid"), ("dorval-holiday.json", "grid"),
        ("bob-birnie-monthly.json", "month"), ("bob-birnie-holiday.json", "month"),
        ("beaconsfield-week-44.json", "week"), ("beaconsfield-week-43.json", "week"),
    ],
)  # fmt: skip
def test_reader_output_matches_golden_json(golden, reader):
    expected = json.loads((GOLDEN / golden).read_text(encoding="utf-8"))
    path = DEC1 / expected["source"]
    if reader == "grid":
        got = [{"weekday": c.weekday, "start": hm(c.start), "end": hm(c.end), "label": c.label}
               for c in read_grid(path)]  # fmt: skip
        assert got == expected["cells"]
    else:
        doc = read_month(path, TODAY) if reader == "month" else read_week(path, TODAY)
        got = [{"date": str(s.day), "start": hm(s.start), "end": hm(s.end), "label": s.label}
               for s in doc.slots]  # fmt: skip
        assert got == expected["slots"]
