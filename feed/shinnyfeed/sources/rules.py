"""Rule-based sessions from config/rules.yaml, plus a watcher on the source text."""

from __future__ import annotations

import hashlib
import re
from datetime import date, datetime, time, timedelta
from functools import cache
from pathlib import Path

import yaml

from shinnyfeed.dates import TZ, iso
from shinnyfeed.models import Notice, ScheduleResult, Session
from shinnyfeed.sessions import session_id
from shinnyfeed.sources.base import ParseError, html

CONFIG = Path(__file__).resolve().parents[2] / "config" / "rules.yaml"
DAYS = ("mon", "tue", "wed", "thu", "fri", "sat", "sun")


@cache
def rule_sets() -> dict:
    return yaml.safe_load(CONFIG.read_text(encoding="utf-8"))


def watched_text(page_html: str, start: str, end: str) -> str:
    text = re.sub(r"\s+", " ", (html(page_html).body or html(page_html).root).text(separator=" "))
    i = text.find(start)
    if i < 0:
        raise ParseError(f"watched text {start!r} not found")
    j = text.find(end, i)
    if j < 0:
        raise ParseError(f"watched text end {end!r} not found")
    return text[i : j + len(end)]


def watch_hash(page_html: str, watch: dict) -> str:
    block = watched_text(page_html, watch["from"], watch["to"])
    return hashlib.sha256(block.encode()).hexdigest()[:16]


def _hm(text: str) -> time:
    h, m = text.split(":")
    return time(int(h), int(m))


def expand(
    set_id: str, today: date, days: int = 14, facilities: list[str] | None = None
) -> ScheduleResult:
    spec = rule_sets()[set_id]
    result = ScheduleResult()
    for facility_id in facilities if facilities is not None else spec["facilities"]:
        for rule in spec["rules"]:
            lo, hi = rule["from"], rule["to"]
            for offset in range(days + 1):
                day = today + timedelta(days=offset)
                if not lo <= day <= hi:
                    continue
                slot = rule["slots"].get(DAYS[day.weekday()])
                if not slot:
                    continue
                a, b = slot.split("-")
                start = iso(datetime.combine(day, _hm(a), TZ))
                result.sessions.append(
                    Session(
                        id=session_id(facility_id, start, rule["activity"], rule["title"]),
                        facility_id=facility_id,
                        activity=rule["activity"],
                        title=rule["title"],
                        raw_label=rule["label"],
                        age_min=rule.get("ageMin"),
                        age_max=rule.get("ageMax"),
                        start=start,
                        end=iso(datetime.combine(day, _hm(b), TZ)),
                        source_id=set_id,
                        method="rule",
                    )
                )
        if spec.get("notice"):
            result.notices.append(
                Notice(facility_id=facility_id, text=spec["notice"], url=spec["url"])
            )
    return result
