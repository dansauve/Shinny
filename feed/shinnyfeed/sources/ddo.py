"""DDO outdoor conditions (Soluqual): status from the row class `etat-*`, one facility per park."""

from __future__ import annotations

from collections import defaultdict

from shinnyfeed.dates import iso, parse_stamp
from shinnyfeed.models import SourceResult, Status
from shinnyfeed.sources.base import Context, ParseError, best_state, html

PAGE = "ddo-outdoor-en"
STATES = {"etat-Good": "good", "etat-Passable": "fair", "etat-Close": "closed"}
ICE_GROUPS = ("Hockey rink", "Public skating", "Skating rink")


def parse(pages: dict[str, str], ctx: Context) -> SourceResult:
    tree = html(pages[PAGE])
    by_key = ctx.catalogue.by_match("ddo")
    result = SourceResult()
    rows: dict[str, list[tuple[str, str, str, str | None]]] = defaultdict(list)
    groups_seen = []

    for table in tree.css("table.etat-table"):
        group_node = table.css_first("th.group-name")
        if group_node is None:
            continue  # the legend table
        group = group_node.text(strip=True)
        groups_seen.append(group)
        if group not in ICE_GROUPS:
            continue
        for tr in table.css("tbody tr"):
            th = tr.css_first("th")
            if th is None:
                continue
            park = th.text(strip=True)
            classes = (tr.attributes.get("class") or "").split()
            etat = next((c for c in classes if c.startswith("etat-")), None)
            state = STATES.get(etat or "", "unknown")
            if state == "unknown":
                result.warnings.append(f"DDO {park} ({group}): unknown row class {etat!r}")
            label = {"good": "Good", "fair": "Fair", "closed": "Closed"}.get(state, etat or "?")
            rows[park].append((group, state, label, th.attributes.get("title")))

    if not any(g in ICE_GROUPS for g in groups_seen):
        raise ParseError(f"no ice groups found (saw {groups_seen})")

    for park, items in rows.items():
        if park not in by_key:
            result.warnings.append(f"new DDO park not in facilities.yaml: {park}")
            continue
        stamps = [parse_stamp(t, ctx.today) for _, _, _, t in items if t]
        stamps = [s for s in stamps if s is not None]
        result.status.append(
            Status(
                facility_id=by_key[park],
                state=best_state([s for _, s, _, _ in items]),
                raw_label=" · ".join(f"{g}: {label}" for g, _, label, _ in items),
                city_updated_at=iso(max(stamps)) if stamps else None,
                observed_at=ctx.observed_at,
                source_id="ddo-outdoor-status",
            )
        )
    return result
