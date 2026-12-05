"""Build: offline end to end, stale handling, 304 reuse, hours gate, state writes."""

import json
import shutil
from dataclasses import replace
from datetime import UTC, date, datetime, timedelta
from types import SimpleNamespace

import httpx
import pytest
from conftest import DEC1, DEC2, DEC3, DEC4

from shinnyfeed import build as b
from shinnyfeed.http import Fetcher
from shinnyfeed.sources.status import STATUS_SOURCES
from shinnyfeed.validate import check_feed

NOW = datetime(2026, 12, 1, 17, 0, tzinfo=UTC)
TODAY = date(2026, 12, 1)


def offline_build(catalogue, folder, state, now=NOW, schedules=False):
    """Status-only by default; schedule sources have their own tests (test_build_schedules.py).

    DEC2 (Kirkland's outdoor JSON), DEC3 (Kirkland's outdoor page and Holleuffer PDF) and DEC4
    (DDO's arenas page), captured later, sit on top of the Dec 1 folder.
    """
    loader = b.OfflinePages(folder, DEC2, DEC3, DEC4)
    return b.build(catalogue, loader, now, TODAY, state, schedules=schedules)


def by_source(feed, source_id):
    return [s for s in feed["status"] if s["sourceId"] == source_id]


def test_offline_build_from_fixtures_validates(catalogue):
    feed, state, runs = offline_build(
        catalogue, DEC1, b.load_state(DEC1 / "missing.json"), schedules=True
    )
    check_feed(feed)
    assert all(r.entry.ok for r in runs)
    assert len(feed["facilities"]) == len(catalogue.entries)
    assert [s["id"] for s in feed["sources"]] == [
        "dorval-conditions",
        "ddo-outdoor-status",
        "pointe-claire-outdoor-status",
        "kirkland-outdoor-status",
        "montreal-pfdrox-status",
        "beaconsfield-weekly-html",
        "beaconsfield-next-week-pdf",
        "dorval-covered-season-pdf",
        "dorval-covered-holiday-pdf",
        "bob-birnie-monthly-pdf",
        "bob-birnie-holiday-pdf",
        "ddo-arenas-rule",
        "kirkland-arena-rule",
        "kirkland-holleuffer-pdf",
        "dorval-outdoor-rule",
    ]
    # Holleuffer: 33 a week, Tue Dec 1 to Tue Dec 15 is two weeks plus a Tuesday (5)
    holleuffer = [s for s in feed["sessions"] if s["sourceId"] == "kirkland-holleuffer-pdf"]
    assert len(holleuffer) == 2 * 33 + 5
    assert len(feed["sessions"]) == 163 + 71 and len(feed["notices"]) == 4
    assert len(feed["status"]) == 6 + 14 + 10 + 5 + 6
    # Outdoor rinks that are catalogued (on the map) but no source reports on: Beaconsfield's
    # six, Sainte-Anne-de-Bellevue's two and Baie-D'Urfé's three
    reported = {s["facilityId"] for s in feed["status"]}
    for city, count in [("beaconsfield", 7), ("sainte-anne-de-bellevue", 2), ("baie-durfe", 3)]:
        ids = {f["id"] for f in feed["facilities"] if f["city"] == city}
        assert len(ids) == count, city
        assert not ids & reported, city
    silent = {
        f["id"]
        for f in feed["facilities"]
        if f["city"] in ("sainte-anne-de-bellevue", "baie-durfe")
    }
    assert {f["kind"] for f in feed["facilities"] if f["id"] in silent} == {"outdoor"}
    assert not silent & {s["facilityId"] for s in feed["sessions"]}
    assert feed["generatedAt"] == "2026-12-01T17:00:00Z"
    assert feed["family"]["favourites"] == [
        "dorval-covered-rink",
        "beaconsfield-arena",
        "kirkland-arena",
    ]
    assert not any(s["stale"] for s in feed["status"])
    assert set(state["sources"]) == {s["id"] for s in feed["sources"]}
    # parser keys and coordinate notes stay private
    assert "match" not in feed["facilities"][0] and "coords" not in feed["facilities"][0]


def test_broken_source_keeps_last_good(catalogue, tmp_path):
    _, good_state, _ = offline_build(catalogue, DEC1, {"version": 1, "sources": {}})

    broken = tmp_path / "fixtures"
    shutil.copytree(DEC1, broken)
    (broken / "dorval-conditions" / "page.html").write_text("<html>Down for maintenance</html>")
    later = NOW + timedelta(hours=1)
    feed, new_state, runs = offline_build(catalogue, broken, good_state, now=later)

    check_feed(feed)  # a failing source never breaks the feed
    dorval = next(s for s in feed["sources"] if s["id"] == "dorval-conditions")
    assert dorval["ok"] is False
    assert "ParseError" in dorval["error"]
    assert dorval["lastSuccessAt"] == "2026-12-01T17:00:00Z"  # the earlier good run
    stale = by_source(feed, "dorval-conditions")
    assert len(stale) == 6 and all(s["stale"] for s in stale)
    covered = next(s for s in stale if s["facilityId"] == "dorval-covered-rink")
    assert covered["state"] == "open" and covered["observedAt"] == "2026-12-01T17:00:00Z"
    # other sources unaffected
    ddo = by_source(feed, "ddo-outdoor-status")
    assert len(ddo) == 14 and not any(s["stale"] for s in ddo)
    assert new_state["sources"]["dorval-conditions"] == good_state["sources"]["dorval-conditions"]


def test_half_parsed_source_is_rejected(catalogue, tmp_path):
    """A page missing one rink fails validation instead of publishing a partial list."""
    _, good_state, _ = offline_build(catalogue, DEC1, {"version": 1, "sources": {}})
    partial = tmp_path / "fixtures"
    shutil.copytree(DEC1, partial)
    path = partial / "dorval-conditions" / "page.html"
    html = path.read_text(encoding="utf-8")
    path.write_text(html.replace("accordion-content-ice-surface-arboretum", "accordion-x"))
    feed, _, _ = offline_build(catalogue, partial, good_state)
    dorval = next(s for s in feed["sources"] if s["id"] == "dorval-conditions")
    assert dorval["ok"] is False and "missing status" in dorval["error"]
    assert all(s["stale"] for s in by_source(feed, "dorval-conditions"))


def test_failure_without_last_good_publishes_nothing_for_that_source(catalogue, tmp_path):
    folder = tmp_path / "fixtures"
    shutil.copytree(DEC1, folder)
    (folder / "ddo-outdoor-en" / "page.html").unlink()
    feed, state, _ = offline_build(catalogue, folder, {"version": 1, "sources": {}})
    ddo = next(s for s in feed["sources"] if s["id"] == "ddo-outdoor-status")
    assert ddo["ok"] is False and ddo["lastSuccessAt"] is None
    assert by_source(feed, "ddo-outdoor-status") == []
    assert "ddo-outdoor-status" not in state["sources"]
    check_feed(feed)


def test_schema_invalid_record_fails_its_source_not_the_feed(catalogue):
    """A record the schema rejects (here a cityUpdatedAt that isn't a timestamp) fails its own
    source, which keeps its last good data. Left to check_feed, it would stop every source."""
    _, good_state, _ = offline_build(catalogue, DEC1, {"version": 1, "sources": {}})
    dorval = next(s for s in STATUS_SOURCES if s.id == "dorval-conditions")

    def bad_parse(pages, ctx):
        result = dorval.parse(pages, ctx)
        result.status[0].city_updated_at = "Dec 1, 9 a.m."
        return result

    sources = tuple(replace(s, parse=bad_parse) if s is dorval else s for s in STATUS_SOURCES)
    loader = b.OfflinePages(DEC1, DEC2, DEC3)
    later = NOW + timedelta(hours=1)
    feed, new_state, _ = b.build(
        catalogue, loader, later, TODAY, good_state, sources=sources, schedules=False
    )
    check_feed(feed)
    entry = next(s for s in feed["sources"] if s["id"] == "dorval-conditions")
    assert entry["ok"] is False and "cityUpdatedAt" in entry["error"]
    assert len(by_source(feed, "dorval-conditions")) == 6
    assert all(s["stale"] for s in by_source(feed, "dorval-conditions"))
    assert not any(s["stale"] for s in by_source(feed, "ddo-outdoor-status"))
    assert new_state["sources"]["dorval-conditions"] == good_state["sources"]["dorval-conditions"]


def live_loader(handler):
    client = httpx.Client(transport=httpx.MockTransport(handler))
    return b.LivePages(Fetcher(client, sleep=lambda _: None))


def fixture_handler(etags: dict[str, str] | None = None, not_modified: bool = False):
    from shinnyfeed.sources.registry import SOURCES

    by_url = {s.url: s.id for s in SOURCES}

    def handler(request: httpx.Request) -> httpx.Response:
        if request.url.path == "/robots.txt":
            return httpx.Response(404)
        page_id = by_url[str(request.url)]
        if not_modified and request.headers.get("if-none-match") == f'"{page_id}"':
            return httpx.Response(304)
        files = (DEC1 / page_id / "page.html", DEC2 / page_id / "page.json")
        body = next(f for f in files if f.exists()).read_bytes()
        return httpx.Response(200, content=body, headers={"etag": f'"{page_id}"'})

    return handler


def test_live_loader_sends_validators_and_reuses_on_304(catalogue):
    feed1, state1, _ = b.build(
        catalogue, live_loader(fixture_handler()), NOW, TODAY, b.load_state(DEC1 / "x")
    )
    assert (
        state1["sources"]["dorval-conditions"]["validators"]["dorval-conditions"]["etag"]
        == '"dorval-conditions"'
    )

    later = NOW + timedelta(minutes=20)
    loader = live_loader(fixture_handler(not_modified=True))
    feed2, state2, runs = b.build(catalogue, loader, later, TODAY, state1, schedules=False)
    dorval_run = next(r for r in runs if r.entry.id == "dorval-conditions")
    assert dorval_run.entry.ok and any("304" in w for w in dorval_run.warnings)
    assert by_source(feed2, "dorval-conditions") == [
        {**s, "observedAt": "2026-12-01T17:20:00Z"} for s in by_source(feed1, "dorval-conditions")
    ]
    # multi-page Montreal never uses validators, so it is fully re-fetched
    mtl = next(r for r in runs if r.entry.id == "montreal-pfdrox-status")
    assert mtl.entry.ok and mtl.warnings == []


def test_304_without_last_good_fails_and_forgets_its_validators(catalogue):
    """Validators in state with no records (a hand-edited state file): the server's 304 can't
    be served from anything, and keeping the validators would get 304 on every run."""
    etag = {"dorval-conditions": {"etag": '"dorval-conditions"', "lastModified": None}}
    state = {"version": 1, "sources": {"dorval-conditions": {"validators": etag}}}
    loader = live_loader(fixture_handler(not_modified=True))
    feed, new_state, _ = b.build(catalogue, loader, NOW, TODAY, state, schedules=False)
    check_feed(feed)
    dorval = next(s for s in feed["sources"] if s["id"] == "dorval-conditions")
    assert dorval["ok"] is False and "304" in dorval["error"]
    assert by_source(feed, "dorval-conditions") == []
    assert "dorval-conditions" not in new_state["sources"]


def test_http_error_marks_source_stale(catalogue):
    feed1, state1, _ = b.build(
        catalogue, live_loader(fixture_handler()), NOW, TODAY, {"version": 1, "sources": {}}
    )

    def handler(request):
        if "dorval" in request.url.host:
            return httpx.Response(403, headers={"cf-mitigated": "challenge"})
        return fixture_handler()(request)

    feed2, _, _ = b.build(
        catalogue, live_loader(handler), NOW + timedelta(hours=1), TODAY, state1, schedules=False
    )
    dorval = next(s for s in feed2["sources"] if s["id"] == "dorval-conditions")
    assert dorval["ok"] is False and "403" in dorval["error"] and "cloudflare" in dorval["error"]
    assert all(s["stale"] for s in by_source(feed2, "dorval-conditions"))


@pytest.mark.parametrize(
    ("utc", "inside"),
    [
        (datetime(2026, 12, 1, 10, 59, tzinfo=UTC), False),  # 5:59 EST
        (datetime(2026, 12, 1, 11, 0, tzinfo=UTC), True),  # 6:00 EST
        (datetime(2026, 12, 2, 3, 59, tzinfo=UTC), True),  # 22:59 EST
        (datetime(2026, 12, 2, 4, 0, tzinfo=UTC), False),  # 23:00 EST
        (datetime(2026, 7, 1, 10, 0, tzinfo=UTC), True),  # 6:00 EDT
        (datetime(2026, 7, 1, 3, 0, tzinfo=UTC), False),  # 23:00 EDT
    ],
)
def test_hours_gate_follows_toronto_time(utc, inside):
    assert b.in_hours(utc, "6-23") is inside


def test_state_written_only_on_change_or_refresh(catalogue):
    _, state1, _ = offline_build(catalogue, DEC1, {"version": 1, "sources": {}})
    _, state2, _ = offline_build(catalogue, DEC1, state1, now=NOW + timedelta(minutes=20))
    assert not b.state_changed(state1, state2, NOW + timedelta(minutes=20))
    _, state3, _ = offline_build(catalogue, DEC1, state1, now=NOW + timedelta(hours=7))
    assert b.state_changed(state1, state3, NOW + timedelta(hours=7))
    edited = json.loads(json.dumps(state2))
    edited["sources"]["dorval-conditions"]["fingerprint"] = "different"
    assert b.state_changed(state1, edited, NOW + timedelta(minutes=20))


def test_main_offline_writes_feed_and_log(tmp_path, monkeypatch):
    monkeypatch.delenv("GITHUB_OUTPUT", raising=False)
    out = tmp_path / "public" / "v1" / "feed.json"
    state = tmp_path / "state.json"
    args = [
        "--offline",
        str(DEC1),
        str(DEC2),
        str(DEC3),
        str(DEC4),
        "--today",
        "2026-12-01",
        "--out",
        str(out),
        "--state",
        str(state),
    ]
    assert b.main(args) == 0
    feed = json.loads(out.read_text())
    check_feed(feed)
    log = json.loads((out.parent / "build-log.json").read_text())
    assert [s["ok"] for s in log["sources"]] == [True] * 15
    assert state.exists()


def test_attention_leaves_out_routine_warnings(catalogue, tmp_path, monkeypatch, capsys):
    fx = tmp_path / "fx"
    shutil.copytree(DEC4, fx)
    page = fx / "ddo-arenas" / "page.html"
    html = page.read_text(encoding="utf-8")
    page.write_text(html.replace("6:00 p.m. to 7:00 p.m.", "6:30 p.m. to 7:30 p.m."))
    summary = tmp_path / "summary.md"
    monkeypatch.setenv("GITHUB_ACTIONS", "true")
    monkeypatch.setenv("GITHUB_STEP_SUMMARY", str(summary))
    monkeypatch.delenv("GITHUB_OUTPUT", raising=False)
    out = tmp_path / "public" / "v1" / "feed.json"
    args = ["--offline", str(DEC1), str(DEC2), str(DEC3), str(fx), "--today", "2026-12-01"]
    assert b.main([*args, "--out", str(out), "--state", str(tmp_path / "state.json")]) == 0
    log = json.loads((out.parent / "build-log.json").read_text())
    assert any(
        a["source"] == "ddo-arenas-rule" and "changed" in a["note"] for a in log["attention"]
    )
    assert not any("reused" in a["note"] or "replaced" in a["note"] for a in log["attention"])
    printed = capsys.readouterr().out
    assert "::warning title=ddo-arenas-rule::ddo-arenas-rule%3A" not in printed  # message keeps ":"
    assert "::warning title=ddo-arenas-rule::ddo-arenas-rule: watched text" in printed
    assert "| ddo-arenas-rule |" in summary.read_text()


def test_attention_lists_failed_sources():
    entry = SimpleNamespace(id="dorval-conditions", ok=False, error="ParseError: no cards")
    ok = SimpleNamespace(id="ddo-outdoor-status", ok=True, error=None)
    runs = [
        SimpleNamespace(entry=entry, warnings=[]),
        SimpleNamespace(entry=ok, warnings=["not modified (304): reused last good"]),
    ]
    assert b.attention(runs) == [("dorval-conditions", "failed: ParseError: no cards")]


def test_main_skips_outside_hours(tmp_path, monkeypatch):
    gh = tmp_path / "gh_output"
    monkeypatch.setenv("GITHUB_OUTPUT", str(gh))
    out = tmp_path / "feed.json"
    args = ["--now", "2026-12-01T04:30:00+00:00", "--hours", "6-23", "--out", str(out)]
    assert b.main(args) == 0
    assert not out.exists()
    assert gh.read_text() == "skip=true\n"
