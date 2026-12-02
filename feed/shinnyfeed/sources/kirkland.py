"""Kirkland outdoor rinks: the JSON behind the city's status widget, one facility per park.

`/rinks-page/api/v1/rinks/` answers `{"lastUpdated": ISO UTC, "locations": [...]}` where each
location has `boards` and `small` (open | closed | n/a) plus `boardsIce` / `smallIce`
(good | fair | poor | unknown). The widget only shows ice quality on an open rink, and closed
rinks still carry "good", so quality counts only when the rink is open.
"""

from __future__ import annotations

import json
from datetime import datetime

from shinnyfeed.dates import TZ, iso
from shinnyfeed.models import SourceResult, Status
from shinnyfeed.sources.base import Context, ParseError, best_state

PAGE = "kirkland-outdoor"
RINKS = (("boards", "Rink with boards"), ("small", "Small rink"))
ICE = ("good", "fair", "poor")


def rink_state(park: str, rink: str, status: str, ice: str, warnings: list[str]):
    """(state, label) for one rink, or None when the park has no such rink."""
    if status == "n/a":
        return None
    if status == "closed":
        return "closed", "Closed"
    if status == "open":
        if ice in ICE:
            return ice, f"Open, {ice} ice"
        if ice != "unknown":
            warnings.append(f"Kirkland {park} ({rink}): unknown ice quality {ice!r}")
        return "open", "Open"
    warnings.append(f"Kirkland {park} ({rink}): unknown status {status!r}")
    return "unknown", str(status)


def city_stamp(value) -> str | None:
    try:
        return iso(datetime.fromisoformat(str(value).replace("Z", "+00:00")).astimezone(TZ))
    except ValueError:
        return None


def parse(pages: dict[str, str], ctx: Context) -> SourceResult:
    try:
        data = json.loads(pages[PAGE])
    except json.JSONDecodeError as exc:
        raise ParseError(f"not JSON: {exc}") from exc
    locations = data.get("locations") if isinstance(data, dict) else None
    if not isinstance(locations, list) or not locations:
        raise ParseError("no locations in the rinks JSON")

    by_key = ctx.catalogue.by_match("kirkland")
    updated = city_stamp(data.get("lastUpdated")) if isinstance(data, dict) else None
    result = SourceResult()
    for loc in locations:
        park = str(loc.get("name") or loc.get("id"))
        if loc.get("id") not in by_key:
            result.warnings.append(f"new Kirkland park not in facilities.yaml: {park}")
            continue
        rinks = []
        for key, label in RINKS:
            got = rink_state(park, label, loc.get(key), loc.get(f"{key}Ice"), result.warnings)
            if got is not None:
                rinks.append((label, *got))
        result.status.append(
            Status(
                facility_id=by_key[loc["id"]],
                state=best_state([state for _, state, _ in rinks]),
                raw_label=" · ".join(f"{label}: {text}" for label, _, text in rinks) or None,
                city_updated_at=updated,
                observed_at=ctx.observed_at,
                source_id="kirkland-outdoor-status",
            )
        )
    return result
