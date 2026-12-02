"""Every source the feed reads, in one table.

The snapshot script and the build both walk this list. PDF URLs are never stored here:
each `PdfLink` rule matches link text on the parent page, so new weekly or monthly
files are picked up without a code change.
"""

from __future__ import annotations

import re
from dataclasses import dataclass, field
from typing import Literal

Kind = Literal["html", "json", "pdf-parent"]  # json: saved as page.json instead of page.html


@dataclass(frozen=True)
class PdfLink:
    """A PDF discovered on the parent page by its link text."""

    id: str
    text: re.Pattern[str]
    download: bool = True  # False: record the URL only (rules sheets are just linked)


@dataclass(frozen=True)
class Source:
    id: str
    city: str
    url: str
    kind: Kind
    purpose: str
    pdf_links: tuple[PdfLink, ...] = field(default=())


def _rx(pattern: str) -> re.Pattern[str]:
    return re.compile(pattern, re.IGNORECASE)


# Outdoor rinks listed on the Sportplexe article ("Patinoires extérieures"). The city-wide
# conditions page can't be filtered by borough (robots.txt disallows `dc_` query params),
# so each park page is fetched instead.
MONTREAL_PFDROX_PARKS = (
    "parc-grier",
    "parc-brook",
    "parc-alexander",
    "parc-de-roxboro",
    "parc-de-la-rive-boisee",
    "parc-da-ma-baie",
)

SOURCES: tuple[Source, ...] = (
    Source(
        id="dorval-conditions",
        city="dorval",
        url="https://www.ville.dorval.qc.ca/en/leisure-and-culture/sport-and-leisure-activities/winter-facilities-conditions",
        kind="pdf-parent",
        purpose="Status for the covered rink and outdoor rinks; season, holiday and rules PDFs.",
        pdf_links=(
            PdfLink("season", _rx(r"detailed schedule")),
            PdfLink("holiday", _rx(r"holiday schedule")),
            PdfLink("rules", _rx(r"^\s*(rules\b|general rules)"), download=False),
        ),
    ),
    Source(
        id="beaconsfield-schedule",
        city="beaconsfield",
        url="https://www.beaconsfield.ca/en/culture-and-leisure/leisure-and-community-life/public-activities-schedule",
        kind="pdf-parent",
        purpose="Arena sessions this week (HTML table) and the weekly PDFs.",
        pdf_links=(
            PdfLink("next-week", _rx(r"upcoming complete public activity schedule")),
            PdfLink("this-week", _rx(r"^(?!.*upcoming).*complete public activity schedule")),
        ),
    ),
    Source(
        id="beaconsfield-outdoor",
        city="beaconsfield",
        url="https://www.beaconsfield.ca/en/outdoor-rinks-and-ski-trails",
        kind="html",
        purpose="Checked for any per-rink status (none published as of Dec 2026).",
    ),
    Source(
        id="kirkland-arena",
        city="kirkland",
        url="https://www.ville.kirkland.qc.ca/culture-and-recreation/open-activities/skating-and-hockey-arena",
        kind="pdf-parent",
        purpose="Arena sessions. Behind a Cloudflare challenge from datacenter IPs.",
        pdf_links=(PdfLink("schedule", _rx(r"schedule|horaire")),),
    ),
    Source(
        id="kirkland-outdoor",
        city="kirkland",
        url="https://www.ville.kirkland.qc.ca/rinks-page/api/v1/rinks/",
        kind="json",
        purpose="Outdoor rink status: the JSON behind the city's status widget. Unlike the "
        "HTML pages, it answers from datacenter IPs.",
    ),
    Source(
        id="pointe-claire-bob-birnie",
        city="pointe-claire",
        url="https://www.pointe-claire.ca/en/culture-sports-and-recreation/sports-and-leisure/bob-birnie-arena-services-and-activities",
        kind="pdf-parent",
        purpose="Monthly public skating PDF, holiday public activities PDF, page notices.",
        pdf_links=(
            PdfLink("monthly", _rx(r"public skating schedule")),
            PdfLink("holiday", _rx(r"holiday public activities|public activities schedule")),
        ),
    ),
    Source(
        id="pointe-claire-outdoor",
        city="pointe-claire",
        url="https://www.pointe-claire.ca/en/culture-sports-and-recreation/parks-and-outdoor-facilities/outdoor-rinks",
        kind="html",
        purpose="Outdoor rink status table with the city's last-modified stamp.",
    ),
    Source(
        id="ddo-outdoor-en",
        city="ddo",
        url="https://parcs.ddo.qc.ca/en/EtatInstallations/Sports/winter",
        kind="html",
        purpose="Outdoor rink status by row class (Soluqual).",
    ),
    Source(
        id="ddo-outdoor-fr",
        city="ddo",
        url="https://parcs.ddo.qc.ca/fr/EtatInstallations/Sports/winter",
        kind="html",
        purpose="French twin of the DDO status page, used to cross-check class names.",
    ),
    Source(
        id="ddo-arenas",
        city="ddo",
        url="https://ville.ddo.qc.ca/en/play/sports-and-leisure/arenas-and-skating-rinks/",
        kind="html",
        purpose="Public skating rules text (hashed to detect edits).",
    ),
    Source(
        id="montreal-conditions",
        city="montreal",
        url="https://montreal.ca/conditions-des-patinoires-exterieures",
        kind="html",
        purpose="City-wide conditions list (reference only; 12 pages, borough filter disallowed).",
    ),
    *(
        Source(
            id=f"montreal-lieu-{slug}",
            city="montreal",
            url=f"https://montreal.ca/lieux/{slug}",
            kind="html",
            purpose="Pierrefonds-Roxboro park page with outdoor rink condition cards.",
        )
        for slug in MONTREAL_PFDROX_PARKS
    ),
    Source(
        id="montreal-sportplexe-pierrefonds",
        city="montreal",
        url="https://montreal.ca/articles/patinage-libre-interieur-et-exterieur-pierrefonds-roxboro-11257",
        kind="html",
        purpose="Sportplexe Pierrefonds public skating table.",
    ),
)


def by_id(source_id: str) -> Source:
    for source in SOURCES:
        if source.id == source_id:
            return source
    raise KeyError(source_id)
