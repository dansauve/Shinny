"""Dorval winter facilities conditions: status from `c-state--open|closed`."""

from __future__ import annotations

from shinnyfeed.models import SourceResult, Status
from shinnyfeed.sources.base import Context, ParseError, html

PAGE = "dorval-conditions"
STATES = {"c-state--open": "open", "c-state--closed": "closed"}


def ice_cards(tree):
    """Cards after the first section header and before the second ("Snow Hills")."""
    headers = tree.css(".c-section-header__title")
    if len(headers) < 2 or "ice" not in headers[0].text().lower():
        raise ParseError("section headers missing or reordered")
    # Walk the document in order and keep cards that fall between the two headers.
    cards, inside = [], False
    for node in tree.css(".c-section-header__title, .c-rubric-card"):
        if "c-section-header__title" in (node.attributes.get("class") or ""):
            if inside:
                break
            inside = True
            continue
        if inside:
            cards.append(node)
    return cards


def parse(pages: dict[str, str], ctx: Context) -> SourceResult:
    tree = html(pages[PAGE])
    by_key = ctx.catalogue.by_match("dorval")
    result = SourceResult()
    for card in ice_cards(tree):
        header = card.css_first(".c-rubric-card__header")
        key = header.attributes.get("aria-controls") if header else None
        title = card.css_first("h2.c-rubric-card__title")
        name = title.text(strip=True) if title else key
        if key not in by_key:
            result.warnings.append(f"new Dorval card not in facilities.yaml: {key} ({name})")
            continue
        state_node = card.css_first(".c-rubric-card__header .c-state")
        classes = (state_node.attributes.get("class") or "").split() if state_node else []
        state = next((STATES[c] for c in classes if c in STATES), "unknown")
        if state == "unknown":
            result.warnings.append(f"Dorval {key}: no known state class in {classes}")
        label = state_node.css_first(".c-state__title") if state_node else None
        result.status.append(
            Status(
                facility_id=by_key[key],
                state=state,
                raw_label=label.text(strip=True) if label else None,
                city_updated_at=None,
                observed_at=ctx.observed_at,
                source_id="dorval-conditions",
            )
        )
    return result
