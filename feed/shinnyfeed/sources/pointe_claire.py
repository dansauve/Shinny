"""Pointe-Claire outdoor rinks. A status table appears in season; before that, `unknown`."""

from __future__ import annotations

import re

from shinnyfeed.dates import fold, iso, parse_stamp
from shinnyfeed.models import SourceResult, Status
from shinnyfeed.sources.base import Context, ParseError, html

PAGE = "pointe-claire-outdoor"
NOT_PUBLISHED = "Not yet published"


def state_of(label: str) -> str:
    t = fold(label)
    if re.search(r"\b(closed|ferme)", t):
        return "closed"
    if re.search(r"\b(open|ouvert)", t):
        return "open"
    return "unknown"


def match_park(location: str, keys: list[str]) -> str | None:
    t = fold(location)
    hits = [k for k in keys if fold(k) in t]
    return max(hits, key=len) if hits else None


def parse(pages: dict[str, str], ctx: Context) -> SourceResult:
    tree = html(pages[PAGE])
    main = tree.css_first("main") or tree.body
    if main is None or "outdoor" not in fold(main.text())[:2000]:
        raise ParseError("outdoor rinks page content missing")
    by_key = ctx.catalogue.by_match("pointe-claire")
    result = SourceResult()

    stamp = None
    m = re.search(r"Last modification\s*:?\s*([^\n]+)", main.text(separator="\n"))
    if m:
        # "March 25 – 8:54 a.m." -> reuse the generic parser by normalising to "March 25, 8:54 AM"
        raw = re.sub(r"\s*[–-]\s*", ", ", m.group(1)).replace("a.m.", "AM").replace("p.m.", "PM")
        s = parse_stamp(raw, ctx.today)
        stamp = iso(s) if s else None

    found: dict[str, tuple[str, str]] = {}
    for table in main.css("table"):
        head = [fold(c.text()) for c in table.css("tr")[0].css("th,td")] if table.css("tr") else []
        if not any("status" in h or "etat" in h for h in head):
            continue
        status_col = next(i for i, h in enumerate(head) if "status" in h or "etat" in h)
        for tr in table.css("tr")[1:]:
            cells = [c.text(separator=" ", strip=True) for c in tr.css("th,td")]
            if len(cells) <= status_col:
                continue
            key = match_park(" ".join(cells[:status_col]), list(by_key))
            if key is None:
                result.warnings.append(f"Pointe-Claire row not matched: {cells}")
                continue
            found[key] = (state_of(cells[status_col]), cells[status_col])

    for key, facility_id in by_key.items():
        state, label = found.get(key, ("unknown", NOT_PUBLISHED))
        result.status.append(
            Status(
                facility_id=facility_id,
                state=state,
                raw_label=label,
                city_updated_at=stamp if key in found else None,
                observed_at=ctx.observed_at,
                source_id="pointe-claire-outdoor-status",
            )
        )
    return result
