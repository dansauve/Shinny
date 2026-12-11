"""Beaconsfield public activities page: the Arena table for the current week, and the sign-up link
for its `*` sessions."""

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


def arena_card(tree):
    for c in tree.css(".c-rubric-card"):
        title = c.css_first("h2.c-rubric-card__title")
        if title and fold(title.text()).startswith("arena schedule"):
            return c
    raise ParseError("no 'Arena schedule' card")


def signup_url(card) -> str | None:
    """The arena card's "* Online registration is required for Shinny Hockey periods." link, the
    city's Amilia program for its `*` sessions. Read every run: the program changes each season."""
    for a in card.css("a[href]"):
        href = (a.attributes.get("href") or "").strip()
        words = fold(a.text())
        if href.startswith("http") and ("registration" in words or "inscription" in words):
            return href
    return None


def page_signup_url(page_html: str) -> str | None:
    """`signup_url` from the whole page, for the next-week PDF, which says only that sign-up is
    mandatory. None when the page or its arena card can't be read."""
    try:
        return signup_url(arena_card(html(page_html)))
    except ParseError:
        return None


def parse(pages: dict[str, str], ctx: Context) -> ScheduleResult:
    tree = html(pages[PAGE])
    card = arena_card(tree)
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
    result = build_sessions(
        slots, FACILITY, SOURCE_ID, "html", result, registration_url=signup_url(card)
    )
    if any(s.registration and not s.registration_url for s in result.sessions):
        result.warnings.append("arena card has `*` sessions but no registration link")
    return result
