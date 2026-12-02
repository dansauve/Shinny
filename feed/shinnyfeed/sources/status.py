"""The logical status sources published in feed.json `sources`."""

from __future__ import annotations

from shinnyfeed.sources import ddo, dorval, kirkland, montreal, pointe_claire
from shinnyfeed.sources.base import LogicalSource
from shinnyfeed.sources.registry import MONTREAL_PFDROX_PARKS, by_id

STATUS_SOURCES: tuple[LogicalSource, ...] = (
    LogicalSource(
        id="dorval-conditions",
        kind="html-status",
        url=by_id("dorval-conditions").url,
        pages=("dorval-conditions",),
        matcher="dorval",
        parse=dorval.parse,
    ),
    LogicalSource(
        id="ddo-outdoor-status",
        kind="html-status",
        url=by_id("ddo-outdoor-en").url,
        pages=("ddo-outdoor-en",),
        matcher="ddo",
        parse=ddo.parse,
    ),
    LogicalSource(
        id="pointe-claire-outdoor-status",
        kind="html-status",
        url=by_id("pointe-claire-outdoor").url,
        pages=("pointe-claire-outdoor",),
        matcher="pointe-claire",
        parse=pointe_claire.parse,
    ),
    LogicalSource(
        # Reads the JSON behind the city's widget; `url` is the page people see.
        id="kirkland-outdoor-status",
        kind="html-status",
        url="https://www.ville.kirkland.qc.ca/culture-and-recreation/winter-activities/outdoor-skating-rinks",
        pages=("kirkland-outdoor",),
        matcher="kirkland",
        parse=kirkland.parse,
    ),
    LogicalSource(
        id="montreal-pfdrox-status",
        kind="html-status",
        url="https://montreal.ca/conditions-des-patinoires-exterieures",
        pages=tuple(f"montreal-lieu-{slug}" for slug in MONTREAL_PFDROX_PARKS),
        matcher="montreal",
        parse=montreal.parse,
    ),
)
