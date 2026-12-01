"""Month calendar PDFs (Pointe-Claire Bob-Birnie), Sunday to Saturday.

Two flavours share this reader:
- monthly public skating: cells hold a day number and time ranges ("11AM – 12:20PM");
  an optional label follows a range ("9AM – 10:20AM Skating for 55 years and over");
  days from other months are printed in grey and dropped.
- holiday public activities: cells are headed "DEC. 21" and hold LABEL then time pairs.
"""

from __future__ import annotations

import re
from dataclasses import dataclass
from datetime import date

import pdfplumber

from shinnyfeed.dates import MONTHS, fold
from shinnyfeed.pdf.words import inside, lines, text_of
from shinnyfeed.sessions import Slot, parse_range

WEEKDAYS = ("SUNDAY", "MONDAY", "TUESDAY", "WEDNESDAY", "THURSDAY", "FRIDAY", "SATURDAY")
MONTH_ABBR = {
    "JAN.": 1, "FEB.": 2, "MAR.": 3, "APR.": 4, "MAY": 5, "JUN.": 6, "JUL.": 7, "AUG.": 8,
    "SEP.": 9, "SEPT.": 9, "OCT.": 10, "NOV.": 11, "DEC.": 12,
}  # fmt: skip
GREY_MIN = 0.3  # gray-level text above this (0 = black) is an off-month day
_RANGE_RX = re.compile(
    r"\d{1,2}(?::\d{2})?\s*[AP]M\s*[–-]\s*\d{1,2}(?::\d{2})?\s*[AP]M", re.IGNORECASE
)


class MonthError(Exception):
    pass


@dataclass(frozen=True)
class Calendar:
    title: str
    slots: list[Slot]
    first: date | None
    last: date | None


def _is_grey(word: dict) -> bool:
    c = word.get("non_stroking_color")
    if isinstance(c, (tuple, list)) and len(c) == 1:
        return c[0] > GREY_MIN
    return False


def _columns(words: list[dict], rects: list[dict]) -> tuple[list[tuple[float, float]], float]:
    heads = {w["text"]: w for w in words if w["text"] in WEEKDAYS}
    if len(heads) != 7:
        raise MonthError(f"weekday headers: {sorted(heads)}")
    cols = []
    for d in WEEKDAYS:
        w = heads[d]
        cx = (w["x0"] + w["x1"]) / 2
        box = [r for r in rects if r["x0"] <= cx <= r["x1"] and r["top"] <= w["top"] <= r["bottom"]
               and r["width"] < 200]  # fmt: skip
        if not box:
            raise MonthError(f"no header box for {d}")
        r = min(box, key=lambda r: r["width"])
        cols.append((r["x0"], r["x1"]))
    return cols, max(w["bottom"] for w in heads.values())


def _entries(text: str, label_before: bool, default_label: str) -> list[tuple[str, str]]:
    """Split cell text into (label, range) pairs."""
    parts = _RANGE_RX.split(text)
    ranges = _RANGE_RX.findall(text)
    out = []
    for i, rng in enumerate(ranges):
        if label_before:
            label = parts[i].strip()
        else:
            label = parts[i + 1].strip()
            if _RANGE_RX.search(label) or not re.search(r"[A-Za-z]{3}", label):
                label = ""
        out.append((label or default_label, rng))
    return out


def read_month(path, today: date, default_label: str = "PUBLIC SKATING") -> Calendar:
    with pdfplumber.open(path) as pdf:
        page = pdf.pages[0]
        words = page.extract_words(extra_attrs=["non_stroking_color"])
        rects = page.rects
        edges = [e for e in page.edges if e["orientation"] == "v" and e["height"] > 30]
        page_height = page.height
    cols, header_bottom = _columns(words, rects)
    inner = [
        e["bottom"] for e in edges
        if cols[0][0] + 5 < e["x0"] < cols[-1][1] - 5 and e["height"] < page_height * 0.9
    ]  # fmt: skip
    table_bottom = max(inner) if inner else None
    title = text_of([w for w in words if w["bottom"] < header_bottom - 20])

    body = [w for w in words if w["top"] > header_bottom]
    date_lines = []
    for ln in lines(body):
        toks = [w for w in ln if w["text"] not in MONTH_ABBR]
        if len(toks) >= 3 and all(w["text"].isdigit() and int(w["text"]) <= 31 for w in toks):
            date_lines.append(ln)
    if len(date_lines) < 2:
        raise MonthError("no week rows found")
    spacing = date_lines[1][0]["top"] - date_lines[0][0]["top"]

    dated = any(w["text"] in MONTH_ABBR for ln in date_lines for w in ln)
    m = re.search(r"([A-Z]+)\s+(\d{4})", title)
    title_month = MONTHS.get(fold(m[1])) if m else None
    years = [int(y) for y in re.findall(r"\b(20\d\d)\b", title)]
    if not dated and (title_month is None or not years):
        raise MonthError(f"no month/year in title {title!r}")

    slots: list[Slot] = []
    days: list[date] = []
    for wi, ln in enumerate(date_lines):
        top = ln[0]["top"]
        if wi + 1 < len(date_lines):
            bottom = date_lines[wi + 1][0]["top"]
        else:
            bottom = table_bottom if table_bottom and table_bottom > top else top + spacing
        for x0, x1 in cols:
            day_words = [w for w in ln if x0 <= (w["x0"] + w["x1"]) / 2 <= x1]
            num = next((w for w in day_words if w["text"].isdigit()), None)
            if num is None or _is_grey(num):
                continue
            if dated:
                abbr = next((w["text"] for w in day_words if w["text"] in MONTH_ABBR), None)
                if abbr is None:
                    continue
                month = MONTH_ABBR[abbr]
                year = (years[0] if month >= 7 else years[-1]) if years else today.year
            else:
                month, year = title_month, years[0]
            d = date(year, month, int(num["text"]))
            days.append(d)
            cell = [
                w for w in body
                if inside(w, x0, top, x1, bottom - 1, pad=0) and w["top"] > top + 4
                and not _is_grey(w)
            ]  # fmt: skip
            text = text_of(cell)
            for label, rng in _entries(text, label_before=dated, default_label=default_label):
                times = parse_range(rng)
                if times:
                    slots.append(Slot(d, times[0], times[1], label))
    return Calendar(title, slots, min(days) if days else None, max(days) if days else None)
