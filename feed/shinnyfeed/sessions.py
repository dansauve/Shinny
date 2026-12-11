"""Build Session records from (date, start, end, label) and keep them sane."""

from __future__ import annotations

import hashlib
import re
from dataclasses import dataclass
from datetime import date, datetime, time, timedelta

from shinnyfeed.dates import TZ, iso
from shinnyfeed.models import ScheduleResult, Session
from shinnyfeed.taxonomy import classify

MAX_PER_DAY = 12


@dataclass(frozen=True)
class Slot:
    """One raw schedule entry before classification."""

    day: date
    start: time
    end: time
    label: str


def session_id(facility_id: str, start: str, activity: str, title: str) -> str:
    """Stable id. The title is included because two `other` sessions (ringette and figure
    skating on two rinks) can start at the same time."""
    key = f"{facility_id}|{start}|{activity}|{title}"
    return hashlib.sha1(key.encode()).hexdigest()[:12]


_TIME = re.compile(
    r"(?P<h>\d{1,2})(?:\s*(?::|h)\s*(?P<m>\d{2}))?\s*(?P<ap>a\.?m\.?|p\.?m\.?)?", re.IGNORECASE
)


def parse_time(text: str, default_ap: str | None = None) -> time:
    """'13:00', '6:30', '1PM', '12:20PM', '9 a.m.', '19 h 30', 'midi', 'noon'."""
    t = text.strip().lower()
    if t in ("midi", "noon"):
        return time(12, 0)
    m = _TIME.fullmatch(t.replace(" ", "")) or _TIME.search(t)
    if not m:
        raise ValueError(f"not a time: {text!r}")
    h, mi = int(m["h"]), int(m["m"] or 0)
    ap = (m["ap"] or default_ap or "").replace(".", "").lower()
    if ap == "pm" and h != 12:
        h += 12
    elif ap == "am" and h == 12:
        h = 0
    return time(h, mi)


_RANGE = re.compile(
    r"(?P<a>\d{1,2}(?:\s*[:h]\s*\d{2})?\s*(?:[ap]\.?\s?m\.?)?)\s*(?:[-–—]|to|à|a)\s*"
    r"(?P<b>\d{1,2}(?:\s*[:h]\s*\d{2})?\s*(?:[ap]\.?\s?m\.?)?)",
    re.IGNORECASE,
)


def parse_range(text: str) -> tuple[time, time] | None:
    """'11:30 - 12:50', '1PM – 2:20PM', '9:30 AM – 10:50 AM', '9 a.m. to 10:30 a.m.'."""
    m = _RANGE.search(text)
    if not m:
        return None
    b_ap = re.search(r"([ap])\.?\s?m", m["b"], re.IGNORECASE)
    a_ap = re.search(r"([ap])\.?\s?m", m["a"], re.IGNORECASE)
    end = parse_time(m["b"])
    # "1 – 2:20PM": the start borrows the end's meridiem unless that would put it after the end
    default = (b_ap[1].lower() + "m") if (b_ap and not a_ap) else None
    start = parse_time(m["a"], default)
    if default == "pm" and start > end:
        start = parse_time(m["a"], "am")
    return start, end


def fix_meridiem_typo(day: date, start: time, end: time) -> tuple[time, str | None]:
    """'9:30 AM – 10:50 PM' -> 10:50 AM when that gives a plausible 0.5 to 3 h slot."""
    s = datetime.combine(day, start)
    e = datetime.combine(day, end)
    if e - s > timedelta(hours=6) and end.hour >= 12:
        flipped = datetime.combine(day, time(end.hour - 12, end.minute))
        if timedelta(minutes=30) <= flipped - s <= timedelta(hours=3):
            return flipped.time(), f"fixed meridiem typo {start:%H:%M}-{end:%H:%M} on {day}"
    return end, None


def build_sessions(
    slots: list[Slot],
    facility_id: str,
    source_id: str,
    method: str,
    result: ScheduleResult | None = None,
    title_suffix: str = "",
    registration_url: str | None = None,
) -> ScheduleResult:
    """Classify slots into sessions. Skipped labels vanish; unknown ones become `other`.
    `registration_url` is where the source says to sign up, given to the sessions that need it."""
    result = result or ScheduleResult()
    for slot in slots:
        c = classify(slot.label)
        if c is None:
            continue
        if not c.matched:
            result.unmatched_labels.append(slot.label)
            result.warnings.append(f"unmatched label {slot.label!r} -> other")
        end, note = fix_meridiem_typo(slot.day, slot.start, slot.end)
        if note:
            result.warnings.append(f"{facility_id}: {note}")
        start_dt = datetime.combine(slot.day, slot.start, TZ)
        end_dt = datetime.combine(slot.day, end, TZ)
        start_iso = iso(start_dt)
        result.sessions.append(
            Session(
                id=session_id(facility_id, start_iso, c.activity, c.title + title_suffix),
                facility_id=facility_id,
                activity=c.activity,
                title=c.title + title_suffix,
                raw_label=re.sub(r"\s+", " ", slot.label).strip(),
                age_min=c.age_min,
                age_max=c.age_max,
                start=start_iso,
                end=iso(end_dt),
                source_id=source_id,
                method=method,
                registration=c.registration,
                registration_url=registration_url if c.registration else None,
                also_activities=c.also,
            )
        )
    return result


def in_window(session: dict | Session, today: date, days: int = 14) -> bool:
    """Today (including sessions still running... or later today) through today + days."""
    end = session.end if isinstance(session, Session) else session["end"]
    start = session.start if isinstance(session, Session) else session["start"]
    first = datetime.combine(today, time(0, 0), TZ)
    last = datetime.combine(today + timedelta(days=days + 1), time(0, 0), TZ)
    return datetime.fromisoformat(end) > first and datetime.fromisoformat(start) < last
