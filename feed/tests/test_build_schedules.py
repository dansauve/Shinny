"""Schedule sources inside the build: stale handling, PDF reuse, cadence, overrides, LLM."""

import json
import shutil
from dataclasses import replace
from datetime import UTC, date, datetime, timedelta
from types import SimpleNamespace

import pytest
from conftest import DEC1, DEC2, DEC3, DEC4

from shinnyfeed import build as b
from shinnyfeed.models import ScheduleResult
from shinnyfeed.pdf import llm
from shinnyfeed.schedule_run import run_schedules
from shinnyfeed.sessions import Slot, build_sessions
from shinnyfeed.sources import schedules
from shinnyfeed.sources.base import Context
from shinnyfeed.validate import check_feed

NOW = datetime(2026, 12, 1, 17, 0, tzinfo=UTC)


def run(
    catalogue, folder=DEC1, state=None, now=NOW, today=date(2026, 12, 1), force=True,
    overlays=(DEC2, DEC3, DEC4),
):  # fmt: skip
    state = state or {"version": 1, "sources": {}}
    loader = b.OfflinePages(folder, *overlays)
    return b.build(catalogue, loader, now, today, state, force_schedules=force)


def source(feed, sid):
    return next(s for s in feed["sources"] if s["id"] == sid)


def sessions(feed, sid):
    return [s for s in feed["sessions"] if s["sourceId"] == sid]


def warnings(runs, sid):
    return next(r.warnings for r in runs if r.entry.id == sid)


@pytest.fixture(scope="module")
def first(catalogue):
    return run(catalogue)


def test_schedule_sources_published(first):
    feed, state, _ = first
    check_feed(feed)
    season = source(feed, "dorval-covered-season-pdf")
    assert season["url"].endswith("horaire_covered_rink_winter_2026-2027-web.pdf")
    assert len(season["sha256"]) == 64
    holiday = source(feed, "dorval-covered-holiday-pdf")
    assert (holiday["validFrom"], holiday["validTo"]) == ("2026-12-21", "2027-01-03")
    assert source(feed, "beaconsfield-next-week-pdf")["validFrom"] == "2026-12-07"
    # every session is inside today .. today + 14 days
    assert min(s["start"] for s in feed["sessions"]) >= "2026-12-01"
    assert max(s["start"] for s in feed["sessions"]) < "2026-12-16"
    assert {s["method"] for s in feed["sessions"]} == {"html", "pdf", "rule"}
    elves = [s for s in feed["sessions"] if "Elves" in s["title"]]
    assert (
        elves[0]["start"] == "2026-12-13T14:00:00-05:00" and elves[0]["activity"] == "public_skate"
    )


def test_sign_up_links_published(first):
    """Every session that needs sign-up links the city's form: Beaconsfield's from the arena card
    (the next-week PDF takes its page's), Kirkland's from rules.yaml. None other has one."""
    feed = first[0]
    amilia = "https://app.amilia.com/store/fr/loisirs-ville-de-beaconsfield/shop/programs/137436"
    expected = {
        "beaconsfield-weekly-html": amilia,
        "beaconsfield-next-week-pdf": amilia,
        "kirkland-arena-rule": "https://mon.accescite.net/66102/en-ca/",
    }
    needing = [s for s in feed["sessions"] if s.get("registration")]
    assert {s["sourceId"] for s in needing} == set(expected)
    for s in needing:
        assert s["registrationUrl"] == expected[s["sourceId"]], s
    assert not any("registrationUrl" in s for s in feed["sessions"] if not s.get("registration"))


def test_dorval_holiday_overrides_season(catalogue):
    feed, _, runs = run(catalogue, today=date(2026, 12, 22), now=NOW + timedelta(days=21))
    season_days = {s["start"][:10] for s in sessions(feed, "dorval-covered-season-pdf")}
    assert season_days == {"2027-01-04", "2027-01-05"}  # holiday covers Dec 22 .. Jan 3
    holiday = sessions(feed, "dorval-covered-holiday-pdf")
    xmas_eve = [
        (s["start"][11:16], s["end"][11:16], s["title"])
        for s in holiday
        if s["start"].startswith("2026-12-24")
    ]
    assert xmas_eve == [
        ("09:00", "10:30", "Public Skate"),
        ("10:45", "12:00", "Stick & Puck / Ring"),
    ]
    assert not [s for s in holiday if s["start"].startswith("2026-12-25")]
    sat = [
        (s["start"][11:16], s["end"][11:16]) for s in holiday if s["start"].startswith("2026-12-26")
    ]
    assert sat == [("12:00", "17:00")]
    assert any("replaced" in w for w in warnings(runs, "dorval-covered-holiday-pdf"))
    assert any(n["text"] == "Holiday schedule Dec 21 to Jan 3" for n in feed["notices"])


def test_bob_birnie_typo_fixed_and_holiday_sessions(catalogue):
    feed, _, runs = run(catalogue, today=date(2026, 12, 22), now=NOW + timedelta(days=21))
    dec30 = [
        s
        for s in sessions(feed, "bob-birnie-holiday-pdf")
        if s["start"].startswith("2026-12-30T09:30")
    ]
    assert (
        dec30[0]["end"] == "2026-12-30T10:50:00-05:00" and dec30[0]["activity"] == "family_hockey"
    )
    assert any("meridiem" in w for w in warnings(runs, "bob-birnie-holiday-pdf"))
    same_time = [
        s["title"]
        for s in sessions(feed, "bob-birnie-holiday-pdf")
        if s["start"] == "2026-12-22T13:00:00-05:00"
    ]
    assert sorted(same_time) == ["Figure Skating", "Ringette"]


def test_broken_pdf_keeps_last_good(catalogue, first, tmp_path):
    _, good_state, _ = first
    broken = tmp_path / "fx"
    shutil.copytree(DEC1, broken)
    (
        broken / "dorval-conditions" / "season__horaire_covered_rink_winter_2026-2027-web.pdf"
    ).write_bytes(b"%PDF-1.4 garbage")
    feed, new_state, _ = run(catalogue, broken, good_state, now=NOW + timedelta(hours=12))
    season = source(feed, "dorval-covered-season-pdf")
    assert season["ok"] is False and season["lastSuccessAt"] == "2026-12-01T17:00:00Z"
    stale = sessions(feed, "dorval-covered-season-pdf")
    assert len(stale) == 95 and all(s["stale"] for s in stale)
    assert (
        new_state["sources"]["dorval-covered-season-pdf"]["doc"]
        == good_state["sources"]["dorval-covered-season-pdf"]["doc"]
    )
    assert source(feed, "beaconsfield-next-week-pdf")["ok"] is True
    check_feed(feed)


def _with_expand(source_id, expand):
    return tuple(
        replace(s, expand=expand) if s.id == source_id else s for s in schedules.SCHEDULE_SOURCES
    )


def test_unexpandable_doc_fails_its_source_not_the_build(catalogue, first):
    """A kept document that no longer expands (a model or rules.yaml change since it was read)
    publishes nothing for its source; every other source still builds."""
    _, good_state, _ = first

    def boom(doc, ctx):
        raise KeyError("cells")

    later = NOW + timedelta(hours=1)  # not due: the kept document is expanded as is
    ctx = Context(date(2026, 12, 1), "2026-12-01T18:00:00Z", catalogue)
    runs, new_state = run_schedules(
        b.OfflinePages(DEC1, DEC2, DEC3), ctx, good_state, later, "2026-12-01T18:00:00Z",
        force=False, sources=_with_expand("dorval-covered-season-pdf", boom),
    )  # fmt: skip
    season = next(r for r in runs if r.entry.id == "dorval-covered-season-pdf")
    assert season.entry.ok is False and "KeyError" in season.entry.error and season.count == 0
    assert all(r.entry.ok for r in runs if r.entry.id != "dorval-covered-season-pdf")
    kept = good_state["sources"]["dorval-covered-season-pdf"]["doc"]
    assert new_state["dorval-covered-season-pdf"]["doc"] == kept


def test_schema_invalid_session_fails_its_source(catalogue, first):
    """Sessions the schema rejects (an empty title) are checked inside the source's run, so the
    new document is refused and the feed is still written."""
    _, good_state, _ = first
    season = next(s for s in schedules.SCHEDULE_SOURCES if s.id == "dorval-covered-season-pdf")

    def blank_titles(doc, ctx):
        result = season.expand(doc, ctx)
        for s in result.sessions:
            s.title = ""
        return result

    ctx = Context(date(2026, 12, 1), "2026-12-01T18:00:00Z", catalogue)
    runs, new_state = run_schedules(
        b.OfflinePages(DEC1, DEC2, DEC3), ctx, good_state, NOW + timedelta(hours=12),
        "2026-12-01T18:00:00Z", force=True,
        sources=_with_expand("dorval-covered-season-pdf", blank_titles),
    )  # fmt: skip
    run_ = next(r for r in runs if r.entry.id == "dorval-covered-season-pdf")
    assert run_.entry.ok is False and "title" in run_.entry.error and run_.count == 0
    kept = good_state["sources"]["dorval-covered-season-pdf"]["doc"]
    assert new_state["dorval-covered-season-pdf"]["doc"] == kept


def _week(source_id, method, first_day, label="PUBLIC SKATE"):
    from datetime import time

    days = [first_day + timedelta(days=i) for i in range(7)]
    result = ScheduleResult(valid_from=days[0].isoformat(), valid_to=days[-1].isoformat())
    slots = [Slot(d, time(13), time(14, 20), label) for d in days]
    return build_sessions(slots, "beaconsfield-arena", source_id, method, result)


def test_beaconsfield_table_wins_when_both_describe_the_same_week():
    """The city turned its table to Dec 7 to 13 before the "upcoming" PDF link moved on."""
    results = {
        "beaconsfield-weekly-html": _week("beaconsfield-weekly-html", "html", date(2026, 12, 7)),
        "beaconsfield-next-week-pdf": _week(
            "beaconsfield-next-week-pdf", "pdf", date(2026, 12, 7), "PATIN LIBRE PUBLIC SKATING"
        ),
    }
    notes = schedules.apply_overrides(results, schedules.SCHEDULE_SOURCES)
    assert results["beaconsfield-next-week-pdf"].sessions == []
    assert len(results["beaconsfield-weekly-html"].sessions) == 7
    assert notes == ["beaconsfield-weekly-html replaced 7 beaconsfield-next-week-pdf sessions"]
    # The usual case, this week and next, is untouched.
    results["beaconsfield-next-week-pdf"] = _week(
        "beaconsfield-next-week-pdf", "pdf", date(2026, 12, 14)
    )
    assert schedules.apply_overrides(results, schedules.SCHEDULE_SOURCES) == []


def test_a_session_id_is_published_once():
    a = _week("beaconsfield-weekly-html", "html", date(2026, 12, 7))
    b = _week("beaconsfield-next-week-pdf", "pdf", date(2026, 12, 7))
    assert {s.id for s in a.sessions} == {s.id for s in b.sessions}  # same slot, same title
    notes = schedules.drop_duplicates({"x": a, "y": b})
    assert len(a.sessions) == 7 and b.sessions == []
    assert notes == ["y dropped 7 sessions another source has"]


def test_unchanged_pdf_is_not_reparsed(catalogue, first, monkeypatch):
    _, good_state, _ = first

    def boom(*a, **k):
        raise AssertionError("re-parsed an unchanged PDF")

    monkeypatch.setattr(schedules.grid, "read_grid", boom)
    feed, _, runs = run(catalogue, state=good_state, now=NOW + timedelta(hours=12))
    assert source(feed, "dorval-covered-season-pdf")["ok"] is True
    assert "PDF unchanged: reused last parse" in warnings(runs, "dorval-covered-season-pdf")


def test_unchanged_pdf_is_reparsed_once_the_taxonomy_changes(catalogue, first):
    """Some documents keep classified sessions, so a new taxonomy must not reuse them."""
    _, good_state, _ = first
    older = json.loads(json.dumps(good_state))
    doc = older["sources"]["beaconsfield-next-week-pdf"]
    assert doc["taxonomy"]
    doc["taxonomy"] = "an-older-taxonomy"
    # what that older taxonomy made of the mixed mini session
    for s in doc["doc"]["sessions"]:
        s.pop("alsoActivities", None)
    feed, new_state, runs = run(catalogue, state=older, now=NOW + timedelta(hours=12))
    assert "PDF unchanged: reused last parse" not in warnings(runs, "beaconsfield-next-week-pdf")
    mini = [s for s in sessions(feed, "beaconsfield-next-week-pdf") if "Mini" in s["title"]]
    assert [s.get("alsoActivities") for s in mini] == [["ringette"]]
    assert new_state["sources"]["beaconsfield-next-week-pdf"]["taxonomy"] == doc_taxonomy()


def doc_taxonomy():
    from shinnyfeed.taxonomy import fingerprint

    return fingerprint()


def test_schedules_run_twice_a_day(catalogue, first):
    _, good_state, _ = first

    class NoNetwork:
        def page(self, *a):
            raise AssertionError("fetched a schedule page before it was due")

        pdf = load = page

    later = NOW + timedelta(hours=3)
    ctx = Context(date(2026, 12, 1), "x", catalogue)
    runs, st = b.run_schedules(
        NoNetwork(), ctx, good_state, later, "2026-12-01T20:00:00Z", force=False
    )
    assert all(r.entry.ok for r in runs)
    assert all("not due" in r.warnings[0] for r in runs)
    assert sum(len(r.result.sessions) for r in runs) == 163
    # 11 hours later they are due again: the loader is called (and here, fails)
    runs, _ = b.run_schedules(
        NoNetwork(), ctx, good_state, NOW + timedelta(hours=11), "z", force=False
    )
    for r in runs:
        if r.entry.id == "kirkland-arena-rule":  # page optional: rules publish without it
            assert r.entry.ok and "page not fetched" in r.warnings[0]
        else:
            assert not r.entry.ok and "before it was due" in r.entry.error


def test_dorval_outdoor_hours_only_when_open(catalogue):
    src = next(s for s in schedules.SCHEDULE_SOURCES if s.id == "dorval-outdoor-rule")
    doc = {"watch": "96f92014d4421dc8", "expected": "96f92014d4421dc8"}
    closed = Context(date(2026, 12, 7), "x", catalogue, states={"dorval-surrey-rink": "closed"})
    assert src.expand(doc, closed).sessions == []
    opened = Context(date(2026, 12, 7), "x", catalogue, states={"dorval-surrey-rink": "open"})
    got = src.expand(doc, opened).sessions
    assert {s.facility_id for s in got} == {"dorval-surrey-rink"}
    mon = [s for s in got if s.start.startswith("2026-12-07")]
    sat = [s for s in got if s.start.startswith("2026-12-12")]
    assert (mon[0].start[11:16], mon[0].end[11:16]) == ("17:00", "21:00")
    assert (sat[0].start[11:16], sat[0].end[11:16]) == ("09:00", "21:00")
    assert len(got) == 15 and all(s.method == "rule" for s in got)


def test_ddo_rules_match_the_current_page(catalogue):
    """rules.yaml's sha is the Dec 4 page's text. If this fails after a new snapshot, the city
    changed its hours: check the page, update the slots and the sha."""
    _, _, runs = run(catalogue)
    assert not any("changed" in w for w in warnings(runs, "ddo-arenas-rule"))


def test_rule_watcher_flags_changed_text(catalogue, tmp_path):
    fx = tmp_path / "fx"
    shutil.copytree(DEC4, fx)
    page = fx / "ddo-arenas" / "page.html"
    page.write_text(
        page.read_text(encoding="utf-8").replace(
            "6:30 p.m. to 8:00 p.m.", "7:00 p.m. to 8:30 p.m."
        ),
        encoding="utf-8",
    )
    feed, _, runs = run(catalogue, overlays=(DEC2, DEC3, fx))
    assert source(feed, "ddo-arenas-rule")["ok"] is True  # rules still publish
    assert any("changed" in w and "rules.yaml" in w for w in warnings(runs, "ddo-arenas-rule"))


def test_updating_the_sha_clears_the_warning_at_once(catalogue):
    """A document read before rules.yaml was updated keeps the old sha it was read under; the
    check uses rules.yaml as it is now, so the warning goes on the next build."""
    src = next(s for s in schedules.SCHEDULE_SOURCES if s.id == "ddo-arenas-rule")
    ctx = Context(date(2026, 12, 5), "x", catalogue)
    read_before = {"watch": "f9fb1e4ad4108e90", "expected": "faf1d347a292f71f"}
    assert not any("changed" in w for w in src.expand(read_before, ctx).warnings)
    page_moved_on = {"watch": "0123456789abcdef", "expected": "f9fb1e4ad4108e90"}
    (warning,) = [w for w in src.expand(page_moved_on, ctx).warnings if "changed" in w]
    assert "sha 0123456789abcdef, rules.yaml expects f9fb1e4ad4108e90" in warning


def test_ddo_friday_sessions_jan_8_to_feb_19(catalogue):
    src = next(s for s in schedules.SCHEDULE_SOURCES if s.id == "ddo-arenas-rule")

    def fridays(today):
        sessions = src.expand({}, Context(today, "x", catalogue)).sessions
        return sorted(s.start for s in sessions if date.fromisoformat(s.start[:10]).weekday() == 4)

    assert fridays(date(2027, 1, 4)) == ["2027-01-08T18:00:00-05:00", "2027-01-15T18:00:00-05:00"]
    assert fridays(date(2027, 2, 15)) == ["2027-02-19T18:00:00-05:00"]
    assert fridays(date(2026, 12, 7)) == []


def test_ddo_rules_across_dst(catalogue):
    src = next(s for s in schedules.SCHEDULE_SOURCES if s.id == "ddo-arenas-rule")
    ctx = Context(date(2027, 3, 8), "x", catalogue)
    got = {
        s.start[:10]: s.start for s in src.expand({"watch": "a", "expected": None}, ctx).sessions
    }
    assert got["2027-03-13"] == "2027-03-13T18:30:00-05:00"  # Saturday before DST
    assert got["2027-03-14"] == "2027-03-14T13:30:00-04:00"  # Sunday DST starts
    ctx = Context(date(2027, 5, 10), "x", catalogue)
    days = sorted({s.start[:10] for s in src.expand({}, ctx).sessions})
    assert days[-1] == "2027-05-15"  # season end (Sat May 15)


# ---------- LLM fallback ----------


class FakeMessages:
    def __init__(self, payload):
        self.payload = payload
        self.calls = []

    def create(self, **kwargs):
        self.calls.append(kwargs)
        return SimpleNamespace(
            stop_reason="end_turn",
            content=[SimpleNamespace(type="text", text=json.dumps(self.payload))],
            usage=SimpleNamespace(input_tokens=1234, output_tokens=56),
        )


def test_llm_extract_request_and_cache(tmp_path, monkeypatch):
    monkeypatch.setattr(llm, "CACHE_DIR", tmp_path)
    monkeypatch.setenv("SHINNY_LLM_MODEL", "claude-test-model")
    payload = {"sessions": [
        {"date": "2026-12-07", "weekday": -1, "start": "10:00", "end": "10:50", "rawLabel": "PATIN LIBRE | PUBLIC SKATE"},
        {"date": "", "weekday": 2, "start": "09:00", "end": "10:30", "rawLabel": "Patinage libre"},
    ]}  # fmt: skip
    fake = SimpleNamespace(messages=FakeMessages(payload))
    res = llm.extract(b"%PDF-1.4", "abc123", "Beaconsfield Arena", date(2026, 12, 1), client=fake)
    call = fake.messages.calls[0]
    assert call["model"] == "claude-test-model"
    assert call["output_config"]["format"]["type"] == "json_schema"
    assert "tool_choice" not in call
    assert call["messages"][0]["content"][0]["source"]["media_type"] == "application/pdf"
    assert res.slots[0].label == "PATIN LIBRE | PUBLIC SKATE" and res.template[0][0] == 2
    assert res.usage["input_tokens"] == 1234 and not res.cached
    again = llm.extract(b"%PDF-1.4", "abc123", "x", date(2026, 12, 1), client=None)
    assert again.cached and len(fake.messages.calls) == 1


def test_build_uses_llm_when_reader_fails(catalogue, monkeypatch):
    def broken(*a, **k):
        raise ValueError("layout changed")

    monkeypatch.setattr(schedules.weekly_list, "read_week", broken)
    monkeypatch.delenv("ANTHROPIC_API_KEY", raising=False)
    feed, _, _ = run(catalogue)
    assert source(feed, "beaconsfield-next-week-pdf")["ok"] is False  # no key: stale, no LLM

    monkeypatch.setenv("ANTHROPIC_API_KEY", "test")
    fake = llm.LlmResult(
        slots=[Slot(date(2026, 12, 7), *map(lambda t: datetime.strptime(t, "%H:%M").time(), ("10:00", "10:50")), "PATIN LIBRE | PUBLIC SKATE")],
        usage={"model": "m", "input_tokens": 10, "output_tokens": 5},
    )  # fmt: skip
    monkeypatch.setattr(llm, "extract", lambda *a, **k: fake)
    feed, _, runs = run(catalogue)
    assert source(feed, "beaconsfield-next-week-pdf")["ok"] is True
    got = sessions(feed, "beaconsfield-next-week-pdf")
    assert [(s["start"], s["method"], s["title"]) for s in got] == [
        ("2026-12-07T10:00:00-05:00", "llm", "Public Skate")
    ]
    r = next(r for r in runs if r.entry.id == "beaconsfield-next-week-pdf")
    assert r.llm_usage["input_tokens"] == 10 and any("used LLM" in w for w in r.warnings)
