"""Label -> activity, clean title, ages, registration flag."""

from __future__ import annotations

import re
from dataclasses import dataclass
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


def normalize(label: str) -> str:
    """Fold for matching: accents/case off, '*' and pipes as separators, single spaces."""
    t = fold(label.replace("*", " ").replace("|", " / "))
    return re.sub(r"\s+", " ", t).strip(" /")


@cache
def _rules() -> tuple[tuple[re.Pattern[str], dict], ...]:
    raw = yaml.safe_load(CONFIG.read_text(encoding="utf-8"))
    return tuple((re.compile(r["pattern"]), r) for r in raw["rules"])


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
        # Matching ignores spaces too, for PDFs that lose them ("NOPUBLICACTIVITY").
        if rx.search(norm) or rx.search(norm.replace(" ", "")):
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
            )
    return Classified(
        "other",
        re.sub(r"\s+", " ", label.replace("*", "")).strip().title(),
        age_min,
        age_max,
        registration,
        matched=False,
    )
