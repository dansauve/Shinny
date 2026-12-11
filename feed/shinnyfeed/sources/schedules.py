"""Schedule sources: read a page or PDF into a small document, expand it into sessions.

Reading is the expensive, fragile part (network, PDF layout) and runs twice a day; the
document is kept in state (keyed by PDF sha256) so an unchanged PDF is never re-parsed.
Expanding is cheap and runs every build, because "the next 14 days" moves with the clock.
"""

from __future__ import annotations

import re
from collections.abc import Callable
from dataclasses import dataclass
from datetime import date, time, timedelta
from pathlib import Path

from shinnyfeed.dates import parse_date_range
from shinnyfeed.models import Notice, ScheduleResult, Session, SourceKind
from shinnyfeed.pdf import color_grid, grid, month, weekly_list
from shinnyfeed.sessions import Slot, build_sessions, in_window
from shinnyfeed.sources import beaconsfield, rules
from shinnyfeed.sources.base import Context, ParseError

WINDOW_DAYS = 14


@dataclass(frozen=True)
class Input:
    html: str
    page_url: str
    pdf_path: Path | None = None
    pdf_url: str | None = None
    sha256: str | None = None


@dataclass(frozen=True)
class ScheduleSource:
    id: str
    kind: SourceKind
    page: str  # registry id of the page this source reads (or discovers its PDF on)
    facility_ids: tuple[str, ...]
    method: str
    read: Callable[[Input, Context], dict]
    expand: Callable[[dict, Context], ScheduleResult]
    pdf_rule: str | None = None  # link rule id on the page (registry PdfLink.id)
    overrides: tuple[str, ...] = ()  # sources this one replaces between its validFrom/validTo
    llm_facility: str | None = None  # LLM fallback allowed for this PDF (facility description)
    page_optional: bool = False  # rules still publish when the watched page can't be fetched


# ---------- dated documents (sessions stored as-is, filtered to the window) ----------


def _dated_doc(result: ScheduleResult) -> dict:
    return {
        "validFrom": result.valid_from,
        "validTo": result.valid_to,
        "sessions": [s.dump() for s in result.sessions],
        "notices": [n.dump() for n in result.notices],
        "warnings": result.warnings,
    }


def _expand_dated(doc: dict, ctx: Context) -> ScheduleResult:
    sessions = [Session.model_validate(s) for s in doc["sessions"]]
    return ScheduleResult(
        sessions=[s for s in sessions if in_window(s, ctx.today, WINDOW_DAYS)],
        notices=[Notice.model_validate(n) for n in doc.get("notices", [])],
        valid_from=doc.get("validFrom"),
        valid_to=doc.get("validTo"),
        warnings=doc.get("warnings", []),
    )


# ---------- Beaconsfield ----------


def read_beaconsfield_html(inp: Input, ctx: Context) -> dict:
    return _dated_doc(beaconsfield.parse({beaconsfield.PAGE: inp.html}, ctx))


def read_beaconsfield_pdf(inp: Input, ctx: Context) -> dict:
    week = weekly_list.read_week(inp.pdf_path, ctx.today)
    result = ScheduleResult(valid_from=week.first.isoformat(), valid_to=week.last.isoformat())
    return _dated_doc(
        build_sessions(
            week.slots,
            "beaconsfield-arena",
            "beaconsfield-next-week-pdf",
            "pdf",
            result,
            # The PDF only says sign-up is mandatory; the page it hangs from links the form.
            registration_url=beaconsfield.page_signup_url(inp.html),
        )
    )


# ---------- Dorval covered rink (weekly template grids) ----------


def _read_dorval_grid(inp: Input, ctx: Context, holiday: bool) -> dict:
    cells = grid.read_grid(inp.pdf_path)
    title = grid.read_title(inp.pdf_path)
    doc = {
        "title": title,
        "cells": [[c.weekday, c.start.strftime("%H:%M"), c.end.strftime("%H:%M"), c.label]
                  for c in cells],
        "validFrom": None,
        "validTo": None,
        "pdfUrl": inp.pdf_url,
    }  # fmt: skip
    if holiday:
        rng = parse_date_range(title, ctx.today)
        if rng is None:
            raise ParseError(f"holiday PDF without a date range: {title!r}")
        doc["validFrom"], doc["validTo"] = rng[0].isoformat(), rng[1].isoformat()
    return doc


def read_dorval_season(inp: Input, ctx: Context) -> dict:
    return _read_dorval_grid(inp, ctx, holiday=False)


def read_dorval_holiday(inp: Input, ctx: Context) -> dict:
    return _read_dorval_grid(inp, ctx, holiday=True)


def _hm(text: str) -> time:
    h, m = text.split(":")
    return time(int(h), int(m))


def _expand_template(
    doc: dict, ctx: Context, source_id: str, method: str, facility_id: str = "dorval-covered-rink"
) -> ScheduleResult:
    lo = date.fromisoformat(doc["validFrom"]) if doc.get("validFrom") else None
    hi = date.fromisoformat(doc["validTo"]) if doc.get("validTo") else None
    slots = []
    for offset in range(WINDOW_DAYS + 1):
        day = ctx.today + timedelta(days=offset)
        if (lo and day < lo) or (hi and day > hi):
            continue
        for weekday, start, end, label in doc["cells"]:
            if weekday == day.weekday():
                slots.append(Slot(day, _hm(start), _hm(end), label))
    result = ScheduleResult(valid_from=doc.get("validFrom"), valid_to=doc.get("validTo"))
    return build_sessions(slots, facility_id, source_id, method, result)


def expand_dorval_season(doc: dict, ctx: Context) -> ScheduleResult:
    return _expand_template(doc, ctx, "dorval-covered-season-pdf", doc.get("method", "pdf"))


def expand_dorval_holiday(doc: dict, ctx: Context) -> ScheduleResult:
    result = _expand_template(doc, ctx, "dorval-covered-holiday-pdf", doc.get("method", "pdf"))
    lo, hi = date.fromisoformat(doc["validFrom"]), date.fromisoformat(doc["validTo"])
    result.notices.append(
        Notice(
            facility_id="dorval-covered-rink",
            text=f"Holiday schedule {lo:%b} {lo.day} to {hi:%b} {hi.day}",
            from_=doc["validFrom"],
            to=doc["validTo"],
            url=doc.get("pdfUrl"),
        )
    )
    return result


# ---------- Kirkland Holleuffer refrigerated rink (colour-coded weekly template) ----------

HOLLEUFFER = "kirkland-holleuffer-park"
OPEN_STATES = ("open", "good", "fair", "poor")  # Kirkland's "poor" is an open rink, poor ice


def read_holleuffer(inp: Input, ctx: Context) -> dict:
    cells = color_grid.read_color_grid(inp.pdf_path)
    return {
        "title": grid.read_title(inp.pdf_path),
        "cells": [[c.weekday, c.start.strftime("%H:%M"), c.end.strftime("%H:%M"), c.label]
                  for c in cells],
        "validFrom": None,
        "validTo": None,
        "pdfUrl": inp.pdf_url,
    }  # fmt: skip


def expand_holleuffer(doc: dict, ctx: Context) -> ScheduleResult:
    """The PDF has no dates: it is the weekly plan while the rink is open. So, like Dorval's
    outdoor hours, sessions are published only while the rink's live status is open."""
    state = ctx.states.get(HOLLEUFFER, "unknown")
    if state not in OPEN_STATES:
        return ScheduleResult(
            warnings=[f"{HOLLEUFFER} status is {state}: weekly schedule not published"]
        )
    return _expand_template(
        doc, ctx, "kirkland-holleuffer-pdf", doc.get("method", "pdf"), HOLLEUFFER
    )


# ---------- Pointe-Claire Bob-Birnie ----------


def read_bob_birnie_monthly(inp: Input, ctx: Context) -> dict:
    cal = month.read_month(inp.pdf_path, ctx.today)
    result = ScheduleResult(
        valid_from=cal.first.isoformat() if cal.first else None,
        valid_to=cal.last.isoformat() if cal.last else None,
    )
    return _dated_doc(
        build_sessions(cal.slots, "bob-birnie-arena", "bob-birnie-monthly-pdf", "pdf", result)
    )


_PC_HOLIDAY = re.compile(r"holiday public activities schedule from ([^.]+?\d{4})\.", re.I)


def read_bob_birnie_holiday(inp: Input, ctx: Context) -> dict:
    cal = month.read_month(inp.pdf_path, ctx.today)
    result = ScheduleResult(
        valid_from=cal.first.isoformat() if cal.first else None,
        valid_to=cal.last.isoformat() if cal.last else None,
    )
    build_sessions(cal.slots, "bob-birnie-arena", "bob-birnie-holiday-pdf", "pdf", result)
    if result.sessions:
        days = sorted(s.start[:10] for s in result.sessions)
        lo, hi = date.fromisoformat(days[0]), date.fromisoformat(days[-1])
        text = (
            f"Holiday public activities {lo:%b} {lo.day} to {hi:%b} {hi.day}: "
            "Family Hockey, Hockey 12+, ringette and figure skating"
        )
        m = _PC_HOLIDAY.search(re.sub(r"\s+", " ", inp.html))
        if m:
            text = f"Holiday public activities schedule from {m[1]}"
        result.notices.append(
            Notice(facility_id="bob-birnie-arena", text=text, from_=days[0], to=days[-1],
                   url=inp.pdf_url)
        )  # fmt: skip
    return _dated_doc(result)


# ---------- rules ----------


def _read_rule(set_id: str) -> Callable[[Input, Context], dict]:
    def read(inp: Input, ctx: Context) -> dict:
        spec = rules.rule_sets()[set_id]
        if inp.html == "" and spec["watch"].get("optional"):
            return {"watch": None, "expected": spec["watch"].get("sha"), "unchecked": True}
        digest = rules.watch_hash(inp.html, spec["watch"])
        return {"watch": digest, "expected": spec["watch"].get("sha")}

    return read


def _expand_rule(set_id: str) -> Callable[[dict, Context], ScheduleResult]:
    def expand(doc: dict, ctx: Context) -> ScheduleResult:
        spec = rules.rule_sets()[set_id]
        facilities = list(spec["facilities"])
        if spec.get("only_when_open"):
            facilities = [
                f for f in facilities if ctx.states.get(f, "unknown") in ("open", "good", "fair")
            ]
        result = rules.expand(set_id, ctx.today, WINDOW_DAYS, facilities)
        # The page's hash from the last read, against rules.yaml as it is now (not the sha kept
        # with that read): updating the sha clears the warning on the next build, not 11 hours on.
        expected = spec["watch"].get("sha")
        if doc.get("unchecked"):
            result.warnings.append(
                f"{set_id}: {spec['url']} could not be fetched, so the rules were not checked "
                "against it. Re-save the page from a browser to verify."
            )
        elif expected and doc.get("watch") and doc["watch"] != expected:
            result.warnings.append(
                f"{set_id}: watched text on {spec['url']} changed (sha {doc['watch']}, "
                f"rules.yaml expects {expected}). Check the page, update the slots "
                "and the sha."
            )
        return result

    return expand


SCHEDULE_SOURCES: tuple[ScheduleSource, ...] = (
    ScheduleSource(
        id="beaconsfield-weekly-html",
        kind="html-schedule",
        page="beaconsfield-schedule",
        facility_ids=("beaconsfield-arena",),
        method="html",
        read=read_beaconsfield_html,
        expand=_expand_dated,
        # The page's table is this week; the "upcoming" PDF is next week. If the city turns one
        # before the other, both describe the same week: the table wins for its own dates.
        overrides=("beaconsfield-next-week-pdf",),
    ),
    ScheduleSource(
        id="beaconsfield-next-week-pdf",
        kind="pdf-schedule",
        page="beaconsfield-schedule",
        pdf_rule="next-week",
        facility_ids=("beaconsfield-arena",),
        method="pdf",
        read=read_beaconsfield_pdf,
        expand=_expand_dated,
        llm_facility="Beaconsfield Arena (read only the Aréna / Arena column)",
    ),
    ScheduleSource(
        id="dorval-covered-season-pdf",
        kind="pdf-schedule",
        page="dorval-conditions",
        pdf_rule="season",
        facility_ids=("dorval-covered-rink",),
        method="pdf",
        read=read_dorval_season,
        expand=expand_dorval_season,
        llm_facility="Dorval covered rink (weekly template)",
    ),
    ScheduleSource(
        id="dorval-covered-holiday-pdf",
        kind="pdf-schedule",
        page="dorval-conditions",
        pdf_rule="holiday",
        facility_ids=("dorval-covered-rink",),
        method="pdf",
        read=read_dorval_holiday,
        expand=expand_dorval_holiday,
        overrides=("dorval-covered-season-pdf",),
    ),
    ScheduleSource(
        id="bob-birnie-monthly-pdf",
        kind="pdf-schedule",
        page="pointe-claire-bob-birnie",
        pdf_rule="monthly",
        facility_ids=("bob-birnie-arena",),
        method="pdf",
        read=read_bob_birnie_monthly,
        expand=_expand_dated,
        llm_facility="Bob-Birnie Arena, Pointe-Claire (public skating month calendar)",
    ),
    ScheduleSource(
        id="bob-birnie-holiday-pdf",
        kind="pdf-schedule",
        page="pointe-claire-bob-birnie",
        pdf_rule="holiday",
        facility_ids=("bob-birnie-arena",),
        method="pdf",
        read=read_bob_birnie_holiday,
        expand=_expand_dated,
    ),
    ScheduleSource(
        id="ddo-arenas-rule",
        kind="rule",
        page="ddo-arenas",
        facility_ids=tuple(rules.rule_sets()["ddo-arenas-rule"]["facilities"]),
        method="rule",
        read=_read_rule("ddo-arenas-rule"),
        expand=_expand_rule("ddo-arenas-rule"),
    ),
    ScheduleSource(
        id="kirkland-arena-rule",
        kind="rule",
        page="kirkland-arena",
        facility_ids=("kirkland-arena",),
        method="rule",
        read=_read_rule("kirkland-arena-rule"),
        expand=_expand_rule("kirkland-arena-rule"),
        page_optional=True,
    ),
    ScheduleSource(
        id="kirkland-holleuffer-pdf",
        kind="pdf-schedule",
        page="kirkland-outdoor-page",
        pdf_rule="holleuffer",
        facility_ids=(HOLLEUFFER,),
        method="pdf",
        read=read_holleuffer,
        expand=expand_holleuffer,
        llm_facility="Kirkland Holleuffer Park refrigerated outdoor rink (weekly template; each "
        "cell's activity is its fill colour, explained by the legend under the grid)",
        page_optional=True,
    ),
    ScheduleSource(
        id="dorval-outdoor-rule",
        kind="rule",
        page="dorval-conditions",
        facility_ids=tuple(rules.rule_sets()["dorval-outdoor-rule"]["facilities"]),
        method="rule",
        read=_read_rule("dorval-outdoor-rule"),
        expand=_expand_rule("dorval-outdoor-rule"),
    ),
)


def drop_duplicates(results: dict[str, ScheduleResult]) -> list[str]:
    """A session id published once: the same facility, start, activity and title from two
    sources would show twice in the app (and two rows with one id confuse its lists). The
    source listed first in SCHEDULE_SOURCES keeps it."""
    notes, seen = [], set()
    for sid, res in results.items():
        before = len(res.sessions)
        res.sessions = [s for s in res.sessions if not (s.id in seen or seen.add(s.id))]
        if before != len(res.sessions):
            notes.append(f"{sid} dropped {before - len(res.sessions)} sessions another source has")
    return notes


def apply_overrides(
    results: dict[str, ScheduleResult], sources: tuple[ScheduleSource, ...]
) -> list[str]:
    """Holiday sources win over the regular ones they override, for their own dates."""
    notes = []
    for src in sources:
        res = results.get(src.id)
        if not src.overrides or res is None or not res.valid_from or not res.valid_to:
            continue
        lo, hi = res.valid_from, res.valid_to
        for target in src.overrides:
            other = results.get(target)
            if other is None:
                continue
            before = len(other.sessions)
            other.sessions = [
                s for s in other.sessions
                if not (s.facility_id in src.facility_ids and lo <= s.start[:10] <= hi)
            ]  # fmt: skip
            if before != len(other.sessions):
                notes.append(f"{src.id} replaced {before - len(other.sessions)} {target} sessions")
    return notes
