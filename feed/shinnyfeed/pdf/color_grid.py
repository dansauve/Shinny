"""Weekly template where the activity is a cell's colour (Kirkland Holleuffer refrigerated rink).

Every cell is a filled rectangle with only its times printed in it (plus an icon); which
activity it is comes from the fill colour, explained by a legend of coloured swatches under
the grid. Maintenance strips are a colour the legend doesn't list, so they produce nothing.

- Day columns: the 7 grey header rectangles at the top, checked against the letter-spaced
  weekday names printed in them ("L U N D I" / "M O N D A Y").
- Legend: square swatches below the grid; the label is the words to the right of each one.
- Cells: rectangles inside the grid whose fill matches a swatch. Times come from the printed
  text, never from the y position: the cells are not drawn to scale.

Validation: one time range per cell, no time printed outside a legend-coloured cell, each
day's cells in order without overlaps, every day has at least one cell.
"""

from __future__ import annotations

import re
from datetime import time

import pdfplumber

from shinnyfeed.dates import fold
from shinnyfeed.pdf.grid import Cell, GridError
from shinnyfeed.pdf.words import inside, text_of

WEEKDAYS_EN = ("monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday")
_RANGE = re.compile(r"(\d{1,2}):(\d{2})\s*[-–]\s*(\d{1,2}):(\d{2})")
_CLOCK = re.compile(r"\d{1,2}:\d{2}")


def _color(rect: dict) -> tuple | None:
    c = rect.get("non_stroking_color")
    if not rect.get("fill") or not c or not isinstance(c, (list, tuple)):
        return None
    return tuple(round(float(x), 2) for x in c)


def _area(r: dict) -> float:
    return r["width"] * r["height"]


def _dedupe(rects: list[dict]) -> list[dict]:
    """The PDF draws most cells twice (fill, then outline) with the same box."""
    seen, out = set(), []
    for r in rects:
        key = (round(r["x0"]), round(r["top"]), round(r["x1"]), round(r["bottom"]), _color(r))
        if key not in seen:
            seen.add(key)
            out.append(r)
    return out


def _columns(rects: list[dict], words: list[dict]) -> tuple[list[dict], float, float]:
    """The 7 day header boxes (left to right), the header bottom and the grid's left edge."""
    grey = [r for r in rects if (c := _color(r)) and len(set(c)) == 1 and 0.2 < c[0] < 0.8]
    if not grey:
        raise GridError("no grey header boxes")
    top = min(r["top"] for r in grey)
    row = sorted((r for r in grey if abs(r["top"] - top) < 5), key=lambda r: r["x0"])
    # The first box in the header row is the empty corner above the time labels.
    corner, days = row[0], row[1:]
    if len(days) != 7:
        raise GridError(f"{len(days)} day header boxes, expected 7")
    for i, box in enumerate(days):
        letters = [w for w in words if inside(w, box["x0"], box["top"], box["x1"], box["bottom"])]
        name = fold(text_of(letters)).replace(" ", "")
        if WEEKDAYS_EN[i] not in name:
            raise GridError(f"column {i} header reads {name!r}, expected {WEEKDAYS_EN[i]}")
    return days, max(r["bottom"] for r in days), corner["x1"]


def _legend(rects: list[dict], words: list[dict], grid_bottom: float) -> dict[tuple, str]:
    swatches = sorted(
        (
            r
            for r in rects
            if r["top"] > grid_bottom
            and _color(r)
            and r["width"] > 40
            and abs(r["width"] - r["height"]) < 0.2 * r["width"]
        ),
        key=lambda r: r["x0"],
    )
    legend: dict[tuple, str] = {}
    for i, sw in enumerate(swatches):
        right = swatches[i + 1]["x0"] if i + 1 < len(swatches) else float("inf")
        label = text_of([w for w in words if inside(w, sw["x1"], sw["top"], right, sw["bottom"])])
        if label:
            legend[_color(sw)] = label
    if len(legend) < 2:
        raise GridError(f"legend has {len(legend)} labelled colours, expected at least 2")
    return legend


def read_color_grid(path) -> list[Cell]:
    with pdfplumber.open(path) as pdf:
        page = pdf.pages[0]
        words = page.extract_words()
        rects = _dedupe(page.rects)

    days, header_bottom, grid_left = _columns(rects, words)
    # The grid ends at the bottom of the time labels on the left.
    labels = [r for r in rects if r["x1"] <= grid_left + 5 and r["top"] >= header_bottom - 5]
    if not labels:
        raise GridError("no time label boxes left of the grid")
    grid_bottom = max(r["bottom"] for r in labels)
    legend = _legend(rects, words, grid_bottom)

    cells_by_rect = []
    for r in rects:
        color = _color(r)
        if color not in legend:
            continue
        if r["top"] < header_bottom - 5 or r["bottom"] > grid_bottom + 5:
            continue
        cx = (r["x0"] + r["x1"]) / 2
        cols = [i for i, d in enumerate(days) if d["x0"] <= cx <= d["x1"]]
        if len(cols) != 1:
            continue
        cells_by_rect.append((r, cols[0], legend[color]))

    # Each word belongs to the smallest legend-coloured cell around it.
    in_cell: dict[int, list[dict]] = {i: [] for i in range(len(cells_by_rect))}
    for w in words:
        homes = [
            i
            for i, (r, _, _) in enumerate(cells_by_rect)
            if inside(w, r["x0"], r["top"], r["x1"], r["bottom"])
        ]
        if homes:
            in_cell[min(homes, key=lambda i: _area(cells_by_rect[i][0]))].append(w)
        elif _CLOCK.search(w["text"]) and grid_left < w["x0"] and header_bottom < w["top"]:
            if w["bottom"] < grid_bottom:
                raise GridError(f"time {w['text']!r} outside any legend-coloured cell")

    cells: list[tuple[float, Cell]] = []
    for i, (r, col, label) in enumerate(cells_by_rect):
        text = text_of(in_cell[i])
        found = _RANGE.findall(text)
        if len(found) != 1:
            raise GridError(f"{WEEKDAYS_EN[col]} cell at y={r['top']:.0f}: times in {text!r}")
        h1, m1, h2, m2 = (int(x) for x in found[0])
        start, end = time(h1, m1), time(h2, m2)
        if not start < end:
            raise GridError(f"{WEEKDAYS_EN[col]} {text!r}: ends before it starts")
        cells.append((r["top"], Cell(col, start, end, label)))

    for col in range(7):
        day = [c for _, c in sorted((t, c) for t, c in cells if c.weekday == col)]
        if not day:
            raise GridError(f"no sessions on {WEEKDAYS_EN[col]}")
        for a, b in zip(day, day[1:], strict=False):
            if b.start < a.end:
                raise GridError(f"{WEEKDAYS_EN[col]}: {a.start}-{a.end} overlaps {b.start}-{b.end}")
    return sorted((c for _, c in cells), key=lambda c: (c.weekday, c.start))
