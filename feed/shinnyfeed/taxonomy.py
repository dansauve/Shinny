"""Label -> activity, clean title, ages, registration flag."""

from __future__ import annotations

import hashlib
import re
from dataclasses import dataclass, field
from functools import cache
from pathlib import Path

import yaml

from shinnyfeed.dates import fold

CONFIG = Path(__file__).resolve().parent.parent / "config" / "taxonomy.yaml"


@dataclass(frozen=True)
class Classified:
    activity: str
    title: str
    age_min: int | None
    age_max: int | None
    registration: bool
    matched: bool  # False: fell through to `other`, log it
    also: list[str] = field(default_factory=list)  # secondary activities, `also` in taxonomy.yaml


def normalize(label: str) -> str:
    """Fold for matching: accents/case off, '*' and pipes as separators, single spaces."""
    t = fold(label.replace("*", " ").replace("|", " / "))
    return re.sub(r"\s+", " ", t).strip(" /")


@cache
def _config() -> dict:
    return yaml.safe_load(CONFIG.read_text(encoding="utf-8"))


@cache
def fingerprint() -> str:
    """Changes whenever taxonomy.yaml does: a cached parse made under another one is redone."""
    return hashlib.sha256(CONFIG.read_bytes()).hexdigest()[:16]


@cache
def _rules() -> tuple[tuple[re.Pattern[str], dict], ...]:
    return tuple((re.compile(r["pattern"]), r) for r in _config()["rules"])


@cache
def _also_rules() -> tuple[tuple[re.Pattern[str], str], ...]:
    return tuple((re.compile(r["pattern"]), r["activity"]) for r in _config().get("also") or [])


def _matches(rx: re.Pattern[str], norm: str) -> bool:
    # Matching ignores spaces too, for PDFs that lose them ("NOPUBLICACTIVITY").
    return bool(rx.search(norm) or rx.search(norm.replace(" ", "")))


def also_activities(label: str, activity: str) -> list[str]:
    """Secondary activities for a label: each `also` rule that matches, besides `activity`."""
    norm = normalize(label)
    found = [a for rx, a in _also_rules() if a != activity and _matches(rx, norm)]
    return list(dict.fromkeys(found))


def ages(label: str) -> tuple[int | None, int | None]:
    t = fold(label)
    if m := re.search(r"\((\d{1,2})\s*-\s*(\d{1,2})\)", t):
        return int(m[1]), int(m[2])
    if m := re.search(r"\b(\d{1,2})\s*\+", t):
        return int(m[1]), None
    return None, None


def classify(label: str) -> Classified | None:
    """None for labels that are not sessions (maintenance, closed, no activity)."""
    norm = normalize(label)
    registration = label.lstrip().startswith("*") or "<strong>*" in label
    age_min, age_max = ages(label)
    for rx, rule in _rules():
        if _matches(rx, norm):
            if rule.get("skip"):
                return None
            title = rule["title"]
            if age_min is not None and age_max is not None:
                title = f"{title} ({age_min}–{age_max})"
            elif age_min is not None and rule["title"] in ("Adult Shinny",):
                title = f"{title} ({age_min}+)"
            return Classified(
                activity=rule["activity"],
                title=title,
                age_min=rule.get("ageMin", age_min),
                age_max=rule.get("ageMax", age_max),
                registration=registration,
                matched=True,
                also=also_activities(label, rule["activity"]),
            )
    return Classified(
        "other",
        re.sub(r"\s+", " ", label.replace("*", "")).strip().title(),
        age_min,
        age_max,
        registration,
        matched=False,
        also=also_activities(label, "other"),
    )
