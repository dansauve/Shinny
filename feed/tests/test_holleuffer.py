"""Kirkland Holleuffer refrigerated rink: colour-coded weekly PDF, image-link discovery,
last known URL when the page is blocked, sessions only while the rink is open.

The table below is read off the PDF render by hand (docs/SOURCES.md section 14),
independently of the reader output frozen in tests/golden/kirkland-holleuffer.json.
"""

import json
import shutil
from datetime import UTC, date, datetime
from pathlib import Path

import pytest
from conftest import DEC1, DEC2, DEC3

from shinnyfeed import build as b
from shinnyfeed.pdf.color_grid import read_color_grid
from shinnyfeed.pdf.grid import GridError
from shinnyfeed.sources import schedules
from shinnyfeed.sources.base import Context
from shinnyfeed.sources.links import find_pdf_links, resolve_pdf
from shinnyfeed.sources.registry import by_id
from shinnyfeed.validate import check_feed, check_sessions

GOLDEN = Path(__file__).resolve().parent / "golden" / "kirkland-holleuffer.json"
PAGE = DEC3 / "kirkland-outdoor-page" / "page.html"
PDF = DEC3 / "kirkland-outdoor-page" / "holleuffer__2026VF__3_.pdf"
PDF_URL = "https://www.ville.kirkland.qc.ca/client_file/upload/2026VF_(3).pdf"
SRC = next(s for s in schedules.SCHEDULE_SOURCES if s.id == "kirkland-holleuffer-pdf")

H, S = "SH", "SK"  # green cells (shinny hockey & ringette), yellow cells (public skating)
WEEK = {
    0: [("09:00", "13:00", H), ("14:00", "17:15", H), ("17:15", "19:00", S), ("19:15", "22:30", H)],
    1: [("09:00", "10:30", S), ("10:30", "13:00", H), ("14:00", "17:15", H), ("17:15", "19:00", S),
        ("19:15", "22:30", H)],
    2: [("09:00", "13:00", H), ("14:00", "17:15", H), ("17:15", "19:00", S), ("19:15", "22:30", H)],
    3: [("09:00", "13:00", H), ("14:00", "17:15", H), ("17:15", "19:00", S), ("19:15", "22:30", H)],
    4: [("09:00", "10:30", S), ("10:30", "13:00", H), ("14:00", "19:00", H), ("19:15", "21:30", S),
        ("21:30", "22:30", H)],
    5: [("09:00", "10:00", S), ("10:20", "13:30", H), ("13:50", "15:30", S), ("15:45", "20:00", H),
        ("20:20", "21:30", S), ("21:30", "22:30", H)],
    6: [("09:00", "10:00", H), ("10:20", "13:30", S), ("13:50", "17:30", H), ("17:50", "20:00", S),
        ("20:20", "22:30", H)],
}  # fmt: skip
LABELS = {
    H: "HOCKEY & RINGUETTE LIBRE SHINNY HOCKEY & RINGETTE",
    S: "PATIN LIBRE PUBLIC SKATING",
}


def hm(t):
    return t.strftime("%H:%M")


def ctx(today=date(2026, 12, 7), state="good"):
    from shinnyfeed.catalogue import load

    return Context(today, "2026-12-07T17:00:00Z", load(), states={schedules.HOLLEUFFER: state})


# ---------- reader ----------


def test_reader_matches_hand_table():
    got: dict[int, list] = {}
    for c in read_color_grid(PDF):
        got.setdefault(c.weekday, []).append((hm(c.start), hm(c.end), c.label))
    expected = {d: [(a, z, LABELS[k]) for a, z, k in rows] for d, rows in WEEK.items()}
    assert got == expected


def test_reader_output_matches_golden_json():
    expected = json.loads(GOLDEN.read_text(encoding="utf-8"))
    path = DEC3 / expected["source"]
    got = [{"weekday": c.weekday, "start": hm(c.start), "end": hm(c.end), "label": c.label}
           for c in read_color_grid(path)]  # fmt: skip
    assert got == expected["cells"]


def test_reader_rejects_a_pdf_without_the_colour_grid():
    with pytest.raises(GridError):
        read_color_grid(
            DEC1 / "dorval-conditions" / "season__horaire_covered_rink_winter_2026-2027-web.pdf"
        )


# ---------- link discovery ----------


def test_pdf_link_found_from_its_image():
    source = by_id("kirkland-outdoor-page")
    links = find_pdf_links(source, PAGE.read_text(encoding="utf-8"), source.url)
    assert [(x.rule_id, x.url) for x in links] == [("holleuffer", PDF_URL)]
    assert "horaire_patinoire" in links[0].text


def test_only_web_pdf_links_are_found():
    """The URL is fetched and then published for the app to open, so other schemes are skipped."""
    source = by_id("kirkland-outdoor-page")
    page = (
        '<a href="shortcuts://run/horaire_patinoire.pdf">Horaire patinoire</a>'
        '<a href="file:///etc/horaire_patinoire.pdf">Horaire patinoire</a>'
        '<a href="/client_file/upload/2027.pdf">Horaire patinoire</a>'
    )
    links = find_pdf_links(source, page, source.url)
    assert [x.url for x in links] == [
        "https://www.ville.kirkland.qc.ca/client_file/upload/2027.pdf"
    ]


def test_last_known_matches_the_saved_page():
    """If this fails, the city posted a new file: update last_known in registry.py."""
    (rule,) = by_id("kirkland-outdoor-page").pdf_links
    assert rule.last_known == PDF_URL
    source = by_id("kirkland-outdoor-page")
    assert resolve_pdf(source, "holleuffer", PAGE.read_text(encoding="utf-8"), source.url) == (
        PDF_URL,
        None,
    )


def test_last_known_used_only_when_the_page_is_missing():
    source = by_id("kirkland-outdoor-page")
    url, note = resolve_pdf(source, "holleuffer", "", source.url)
    assert url == PDF_URL and "last known" in note
    # A page that loads without the link is an error, not a reason to read an old file.
    with pytest.raises(LookupError):
        resolve_pdf(source, "holleuffer", "<html><body>No schedule</body></html>", source.url)
    moved = '<a href="/client_file/upload/2027.pdf"><img src="/x/horaire_patinoire_2027.png"></a>'
    url, note = resolve_pdf(source, "holleuffer", moved, source.url)
    assert url.endswith("/2027.pdf") and "update last_known" in note


# ---------- sessions ----------


def test_sessions_while_open():
    c = ctx()  # Monday Dec 7
    result = SRC.expand(SRC.read(schedules.Input("", "u", PDF, PDF_URL), c), c)
    check_sessions(result)
    assert len(result.sessions) == 2 * 33 + 4  # Dec 7 to Dec 21 (a Monday: 4 sessions)
    sun = [s for s in result.sessions if s.start.startswith("2026-12-13")]
    assert [
        (s.start[11:16], s.end[11:16], s.title, s.activity, s.also_activities) for s in sun
    ] == [
        ("09:00", "10:00", "Shinny & Ringette", "shinny", ["ringette"]),
        ("10:20", "13:30", "Public Skate", "public_skate", []),
        ("13:50", "17:30", "Shinny & Ringette", "shinny", ["ringette"]),
        ("17:50", "20:00", "Public Skate", "public_skate", []),
        ("20:20", "22:30", "Shinny & Ringette", "shinny", ["ringette"]),
    ]
    assert {s.facility_id for s in result.sessions} == {"kirkland-holleuffer-park"}
    assert sun[0].raw_label == LABELS[H]


@pytest.mark.parametrize("state", ["closed", "unknown"])
def test_no_sessions_unless_the_rink_is_open(state):
    c = ctx(state=state)
    result = SRC.expand(SRC.read(schedules.Input("", "u", PDF, PDF_URL), c), c)
    assert result.sessions == []
    assert any(state in w for w in result.warnings)


def test_open_with_poor_ice_still_publishes():
    c = ctx(state="poor")
    result = SRC.expand(SRC.read(schedules.Input("", "u", PDF, PDF_URL), c), c)
    assert result.sessions


def test_dst_offsets():
    c = ctx(today=date(2027, 3, 13))
    result = SRC.expand(SRC.read(schedules.Input("", "u", PDF, PDF_URL), c), c)
    starts = {}
    for s in result.sessions:
        starts.setdefault(s.start[:10], s.start)
    assert starts["2027-03-13"] == "2027-03-13T09:00:00-05:00"
    assert starts["2027-03-14"] == "2027-03-14T09:00:00-04:00"


# ---------- in the build ----------


def test_build_reads_the_last_known_pdf_when_the_page_is_blocked(catalogue, tmp_path):
    """No saved page (as when Cloudflare challenges the build): the source still publishes,
    and says why."""
    blocked = tmp_path / "2026-12-03"
    shutil.copytree(DEC3, blocked)
    manifest = json.loads((blocked / "manifest.json").read_text())
    manifest["entries"] = [e for e in manifest["entries"] if "pdf_rule" in e]
    (blocked / "manifest.json").write_text(json.dumps(manifest))
    (blocked / "kirkland-outdoor-page" / "page.html").unlink()

    loader = b.OfflinePages(DEC1, DEC2, blocked)
    now = datetime(2026, 12, 1, 17, 0, tzinfo=UTC)
    feed, _, runs = b.build(
        catalogue, loader, now, date(2026, 12, 1), {"version": 1, "sources": {}}
    )
    check_feed(feed)
    run = next(r for r in runs if r.entry.id == "kirkland-holleuffer-pdf")
    assert run.entry.ok and run.count == 2 * 33 + 5
    assert any(w.startswith("page not fetched") for w in run.warnings)
    assert any("last known" in w for w in run.warnings)
    src = next(s for s in feed["sources"] if s["id"] == "kirkland-holleuffer-pdf")
    assert src["url"] == PDF_URL
