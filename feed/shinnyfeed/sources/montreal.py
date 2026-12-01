"""montreal.ca park pages: condition cards with a status badge and a French timestamp."""

from __future__ import annotations

import re

from shinnyfeed.dates import iso, parse_stamp
from shinnyfeed.models import SourceResult, Status
from shinnyfeed.sources.base import Context, ParseError, best_state, html

STATES = {
    "badge-danger": "closed",
    "badge-success": "open",
    "badge-warning": "fair",
}


def slug_of(page_id: str) -> str:
    return page_id.removeprefix("montreal-lieu-")


def parse(pages: dict[str, str], ctx: Context) -> SourceResult:
    by_key = ctx.catalogue.by_match("montreal")
    result = SourceResult()
    for page_id, text in pages.items():
        slug = slug_of(page_id)
        if slug not in by_key:
            result.warnings.append(f"montreal page {slug} not in facilities.yaml")
            continue
        cards = []
        for card in html(text).css(".encart"):
            label = card.css_first(".list-item-label")
            badge = card.css_first(".badge")
            if label is None or badge is None or "installation" not in label.text():
                continue
            kind = card.css_first("strong")
            classes = (badge.attributes.get("class") or "").split()
            badge_class = next((c for c in classes if c.startswith("badge-")), None)
            state = STATES.get(badge_class or "", "unknown")
            if state == "unknown":
                result.warnings.append(f"montreal {slug}: unknown badge class {badge_class!r}")
            content = card.css_first(".list-item-content")
            stamp_text = content.text(separator=" ") if content else ""
            m = re.search(r"Mis à jour le(.*)", stamp_text.replace("\xa0", " "))
            stamp = parse_stamp(m.group(1), ctx.today) if m else None
            cards.append(
                (
                    kind.text(strip=True) if kind else "Patinoire",
                    state,
                    badge.text(strip=True),
                    stamp,
                )
            )
        if not cards:
            raise ParseError(f"montreal {slug}: no condition cards")
        stamps = [c[3] for c in cards if c[3] is not None]
        result.status.append(
            Status(
                facility_id=by_key[slug],
                state=best_state([c[1] for c in cards]),
                raw_label=" · ".join(f"{k}: {label}" for k, _, label, _ in cards),
                city_updated_at=iso(max(stamps)) if stamps else None,
                observed_at=ctx.observed_at,
                source_id="montreal-pfdrox-status",
            )
        )
    return result
