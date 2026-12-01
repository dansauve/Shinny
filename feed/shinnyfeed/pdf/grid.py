"""Weekly template grid (Dorval covered rink, season and holiday).

The PDF draws every cell as a filled rectangle. Columns come from the weekday header
words, time bands from the black row-header rectangles on the left, and merged cells
are simply taller rectangles spanning several bands. Labels are the words inside each
cell rectangle. Never uses flattened text.
"""

from __future__ import annotations

import re
from dataclasses import dataclass
from datetime import time

import pdfplumber

from shinnyfeed.dates import fold
from shinnyfeed.pdf.words import inside, text_of

WEEKDAYS_EN = ("MONDAY", "TUESDAY", "WEDNESDAY", "THURSDAY", "FRIDAY", "SATURDAY", "SUNDAY")
_FR_BAND = re.compile(r"(\d{1,2})\s*h\s*(\d{2}(?![:\d]))?\s*a\s*(\d{1,2})\s*h\s*(\d{2}(?![:\d]))?")


class GridError(Exception):
    pass


@dataclass(frozen=True)
class Cell:
    weekday: int  # 0 = Monday
    start: time
    end: time
    label: str


def _band_time(text: str) -> tuple[time, time]:
    m = _FR_BAND.search(fold(text))
    if not m:
        raise GridError(f"no time in row header {text!r}")
    return time(int(m[1]), int(m[2] or 0)), time(int(m[3]), int(m[4] or 0))


def _overrides(label: str, start: time, end: time) -> tuple[time, time]:
    t = fold(label)
    if m := re.search(r"midi a (\d{1,2}) ?h", t):  # "Midi à 17 h / Noon to 5 p.m."
        return time(12, 0), time(int(m[1]), 0)
    if re.search(r"jusqu.a midi|until noon", t):
        return start, time(12, 0)
    return start, end


def _clean_label(label: str) -> str:
    """Drop the in-cell time notes so the taxonomy sees only the activity words."""
    t = re.sub(r"\((jusqu[^)]*|until noon)\)", " ", label, flags=re.IGNORECASE)
    t = re.sub(r"Midi à \d{1,2} h|Noon to \d{1,2} p\.m\.", " ", t, flags=re.IGNORECASE)
    return re.sub(r"\s+", " ", t).strip()


def read_grid(path) -> list[Cell]:
    with pdfplumber.open(path) as pdf:
        page = pdf.pages[0]
        words = page.extract_words()
        rects = page.rects

    headers = {w["text"]: w for w in words if w["text"] in WEEKDAYS_EN}
    if len(headers) != 7:
        raise GridError(f"weekday headers found: {sorted(headers)}")
    centers = [((headers[d]["x0"] + headers[d]["x1"]) / 2) for d in WEEKDAYS_EN]
    header_bottom = max(w["bottom"] for w in headers.values())

    left = min(centers) - 120
    bands = sorted(
        (
            r
            for r in rects
            if r["x1"] < min(centers) - 40
            and r["width"] > 150
            and 100 <= r["height"] <= 250
            and r["top"] >= header_bottom - 5
        ),
        key=lambda r: r["top"],
    )
    if len(bands) < 5:
        raise GridError(f"only {len(bands)} time bands")
    band_times = []
    for b in bands:
        band_words = [w for w in words if inside(w, b["x0"], b["top"], b["x1"], b["bottom"])]
        band_times.append((b["top"], b["bottom"], *_band_time(text_of(band_words))))
    grid_top, grid_bottom = bands[0]["top"], bands[-1]["bottom"]

    cells: list[Cell] = []
    covered: set[tuple[int, int]] = set()
    for r in rects:
        if not (150 < r["width"] < 260 and r["height"] >= 100):
            continue
        if r["x0"] < left or r["top"] < grid_top - 2 or r["bottom"] > grid_bottom + 2:
            continue
        cols = [i for i, c in enumerate(centers) if r["x0"] <= c <= r["x1"]]
        if len(cols) != 1:
            continue
        spanned = [
            i for i, (top, bottom, _, _) in enumerate(band_times)
            if min(r["bottom"], bottom) - max(r["top"], top) > (bottom - top) * 0.3
        ]  # fmt: skip
        if not spanned:
            continue
        for i in spanned:
            covered.add((cols[0], i))
        label = text_of([w for w in words if inside(w, r["x0"], r["top"], r["x1"], r["bottom"])])
        start, end = band_times[spanned[0]][2], band_times[spanned[-1]][3]
        start, end = _overrides(label, start, end)
        cells.append(Cell(cols[0], start, end, _clean_label(label)))

    expected = {(c, i) for c in range(7) for i in range(len(band_times))}
    if covered != expected:
        raise GridError(f"grid has gaps: {sorted(expected - covered)[:5]}")
    return sorted(cells, key=lambda c: (c.weekday, c.start))


def read_title(path) -> str:
    with pdfplumber.open(path) as pdf:
        page = pdf.pages[0]
        top_words = [w for w in page.extract_words() if w["top"] < page.height * 0.3]
    return text_of(top_words)
