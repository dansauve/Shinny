"""Beaconsfield weekly PDF: three columns (Pool, Arena, Gym); we read the Arena column.

Labels and times sit in separate sub-columns and their baselines differ by up to 1 pt,
so they are paired by y-position, never by text order.
"""

from __future__ import annotations

import re
from dataclasses import dataclass
from datetime import date, timedelta

import pdfplumber

from shinnyfeed.dates import nearest_date
from shinnyfeed.pdf.words import dedupe_overprint, lines
from shinnyfeed.sessions import Slot, parse_range

DAYS_FR = ("LUNDI", "MARDI", "MERCREDI", "JEUDI", "VENDREDI", "SAMEDI", "DIMANCHE")
MONTH2 = {"JA": 1, "FE": 2, "MR": 3, "AV": 4, "MA": 5, "JN": 6, "JL": 7, "AO": 8, "SE": 9,
          "OC": 10, "NO": 11, "DE": 12}  # fmt: skip
_TIME = re.compile(r"^\d{1,2}:\d{2}$")
_WEEK = re.compile(r"(\d{1,2})\s*([A-Z]{2})\s*-\s*(\d{1,2})\s*([A-Z]{2})")
Y_TOL = 2.5


class ListError(Exception):
    pass


@dataclass(frozen=True)
class Week:
    first: date
    last: date
    slots: list[Slot]
    version: str | None


def read_week(path, today: date) -> Week:
    with pdfplumber.open(path) as pdf:
        page = pdf.pages[0]
        words = page.extract_words()

    header = " ".join(w["text"] for w in words if w["top"] < 90)
    m = _WEEK.search(header)
    if not m or m[2] not in MONTH2:
        raise ListError(f"no week in header {header!r}")
    first = nearest_date(MONTH2[m[2]], int(m[1]), today)
    last = first + timedelta(days=6)
    if first.weekday() != 0 or last.day != int(m[3]):
        raise ListError(f"week {m[0]!r} is not Monday to Sunday ({first})")
    version = re.search(r"Version\s*:\s*([\d/]+)", header)

    mondays = sorted((w for w in words if w["text"] == "LUNDI"), key=lambda w: w["x0"])
    if len(mondays) != 3:
        raise ListError(f"expected 3 day columns, found {len(mondays)}")
    left, right = mondays[1]["x0"] - 15, mondays[2]["x0"] - 5
    col = [w for w in words if left <= w["x0"] < right and w["top"] > mondays[1]["top"] - 3]
    notes = [w["top"] for w in col if re.match(r"(Inscription|Mandatory|Tous|All)$", w["text"])]
    if notes:
        col = [w for w in col if w["top"] < min(notes) - 5]

    times = [w for w in col if _TIME.match(w["text"])]
    if not times:
        raise ListError("no times in the arena column")
    time_x = min(w["x0"] for w in times) - 3

    rows = lines(col, tol=Y_TOL)
    slots: list[Slot] = []
    day: date | None = None
    for row in rows:
        labels = [w for w in row if w["x0"] < time_x]
        right_side = [w for w in row if w["x0"] >= time_x]
        first_word = labels[0]["text"] if labels else ""
        if first_word in DAYS_FR:
            day = first + timedelta(days=DAYS_FR.index(first_word))
            continue
        if day is None:
            continue
        label = dedupe_overprint(" ".join(w["text"] for w in labels))
        right_text = " ".join(w["text"] for w in right_side)
        rng = parse_range(right_text) if right_side and _TIME.match(right_side[0]["text"]) else None
        if rng is None:
            continue  # "PAS D'ACTIVITÉ LIBRE / NO PUBLIC ACTIVITY", footnotes
        if not label:
            raise ListError(f"time {right_text!r} on {day} has no label")
        slots.append(Slot(day, rng[0], rng[1], label))
    return Week(first, last, slots, version[1] if version else None)
