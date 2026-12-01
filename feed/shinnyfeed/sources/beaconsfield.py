"""Beaconsfield public activities page: the Arena table for the current week."""

from __future__ import annotations

import re
from datetime import timedelta

from shinnyfeed.dates import WEEKDAYS, fold, parse_date_range
from shinnyfeed.models import ScheduleResult
from shinnyfeed.sessions import Slot, build_sessions, parse_range
from shinnyfeed.sources.base import Context, ParseError, html

PAGE = "beaconsfield-schedule"
FACILITY = "beaconsfield-arena"
SOURCE_ID = "beaconsfield-weekly-html"


def cell_text(node) -> str:
    """Cell text with <br> as a space and the registration '*' kept."""
    return re.sub(r"\s+", " ", node.text(separator=" ")).strip()


def parse(pages: dict[str, str], ctx: Context) -> ScheduleResult:
    tree = html(pages[PAGE])
    card = None
    for c in tree.css(".c-rubric-card"):
        title = c.css_first("h2.c-rubric-card__title")
        if title and fold(title.text()).startswith("arena schedule"):
            card = c
            break
    if card is None:
        raise ParseError("no 'Arena schedule' card")
    title = card.css_first("h2.c-rubric-card__title").text(strip=True)
    week = parse_date_range(title, ctx.today)
    if week is None:
        raise ParseError(f"no date range in {title!r}")
    first, last = week
    if (last - first).days != 6 or first.weekday() != 0:
        raise ParseError(f"{title!r} is not a Monday-to-Sunday week")

    slots, day = [], None
    for tr in card.css("table tr"):
        tds = tr.css("td")
        if not tds:
            continue
        cls = tds[0].attributes.get("class") or ""
        if "table-header" in cls and "secondary" not in cls:
            continue
        if "table-secondary-header" in cls:
            name = fold(tds[0].text())
            if name not in WEEKDAYS:
                raise ParseError(f"unknown weekday {name!r}")
            day = first + timedelta(days=WEEKDAYS[name])
            continue
        if day is None:
            raise ParseError("session row before any weekday")
        label = cell_text(tds[0])
        if len(tds) == 1:  # "NO PUBLIC ACTIVITY" spans both columns
            continue
        times = parse_range(cell_text(tds[1]))
        if times is None:
            raise ParseError(f"no time range in {cell_text(tds[1])!r}")
        slots.append(Slot(day, times[0], times[1], label))

    result = ScheduleResult(valid_from=first.isoformat(), valid_to=last.isoformat())
    return build_sessions(slots, FACILITY, SOURCE_ID, "html", result)
