"""Load config/facilities.yaml and config/family.yaml."""

from __future__ import annotations

import re
from dataclasses import dataclass, field
from pathlib import Path

import yaml

from shinnyfeed.models import Facility, Links

CONFIG = Path(__file__).resolve().parent.parent / "config"
_ID = re.compile(r"^[a-z0-9]+(-[a-z0-9]+)*$")


@dataclass(frozen=True)
class Entry:
    facility: Facility
    coords: str
    match: dict[str, str] = field(default_factory=dict)


@dataclass(frozen=True)
class Catalogue:
    entries: tuple[Entry, ...]
    favourites: tuple[str, ...]

    @property
    def facilities(self) -> list[Facility]:
        return [e.facility for e in self.entries]

    def by_match(self, matcher: str) -> dict[str, str]:
        """Parser key -> facility id for one matcher (dorval, ddo, pointe-claire, montreal...)."""
        return {e.match[matcher]: e.facility.id for e in self.entries if matcher in e.match}

    def ids(self) -> set[str]:
        return {e.facility.id for e in self.entries}


def load(config_dir: Path = CONFIG) -> Catalogue:
    raw = yaml.safe_load((config_dir / "facilities.yaml").read_text(encoding="utf-8"))
    entries: list[Entry] = []
    seen_ids: set[str] = set()
    seen_keys: set[tuple[str, str]] = set()
    for item in raw["facilities"]:
        item = dict(item)
        coords = item.pop("coords", "approx")
        match = item.pop("match", {}) or {}
        item["links"] = Links(**(item.get("links") or raw["defaults"]["links"]))
        facility = Facility(**item)
        if not _ID.match(facility.id):
            raise ValueError(f"bad facility id {facility.id!r}")
        if facility.id in seen_ids:
            raise ValueError(f"duplicate facility id {facility.id!r}")
        if coords not in ("verified", "approx"):
            raise ValueError(f"{facility.id}: coords must be verified or approx")
        seen_ids.add(facility.id)
        for matcher, key in match.items():
            if (matcher, key) in seen_keys:
                raise ValueError(f"duplicate {matcher} match key {key!r}")
            seen_keys.add((matcher, key))
        entries.append(Entry(facility, coords, dict(match)))

    family = yaml.safe_load((config_dir / "family.yaml").read_text(encoding="utf-8"))
    favourites = tuple(family.get("favourites") or [])
    unknown = [f for f in favourites if f not in seen_ids]
    if unknown:
        raise ValueError(f"family favourites not in facilities.yaml: {unknown}")
    return Catalogue(tuple(entries), favourites)
