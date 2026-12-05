"""Find PDF links on a parent page by their link text (never hardcode PDF URLs)."""

from __future__ import annotations

import re
from dataclasses import dataclass
from urllib.parse import urljoin, urlsplit

from selectolax.lexbor import LexborHTMLParser as HTMLParser

from shinnyfeed.sources.registry import Source


@dataclass
class FoundLink:
    rule_id: str
    url: str
    text: str
    download: bool = True


def _link_text(a) -> str:
    """The link's words, or for an image link with none, the image's alt text and file name
    (Kirkland links its rink schedule PDF from `horaire_patinoire_2026.png`)."""
    text = re.sub(r"\s+", " ", a.text(separator=" ")).strip()
    if text:
        return text
    parts = []
    for img in a.css("img"):
        parts += [img.attributes.get("alt") or "", img.attributes.get("src") or ""]
    return " ".join(p.strip() for p in parts if p and p.strip())


def find_pdf_links(source: Source, html: str, base_url: str) -> list[FoundLink]:
    """Match PDF links on a parent page by link text. Deduped by URL, first rule wins."""
    tree = HTMLParser(html)
    seen: dict[str, FoundLink] = {}
    for a in tree.css("a[href]"):
        href = (a.attributes.get("href") or "").strip()
        if not href:
            continue
        url = urljoin(base_url, href)
        parts = urlsplit(url)
        # Web links only: the URL is fetched, then published for the app to open.
        if parts.scheme not in ("http", "https") or not parts.path.lower().endswith(".pdf"):
            continue
        text = _link_text(a)
        for rule in source.pdf_links:
            if rule.text.search(text) and url not in seen:
                seen[url] = FoundLink(rule.id, url, text, rule.download)
                break
    return list(seen.values())


def resolve_pdf(source: Source, rule_id: str, html: str, base_url: str) -> tuple[str, str | None]:
    """The PDF URL for one link rule, plus a note for the build log when it is not simply
    the link found on the page.

    `html == ""` means the parent page could not be fetched (an optional page). Only then is
    the rule's `last_known` URL used. A page that loads but no longer has the link is an error,
    so the source keeps its last good data instead of reading a schedule the city took down.
    """
    rule = next(r for r in source.pdf_links if r.id == rule_id)
    links = [x for x in find_pdf_links(source, html, base_url) if x.rule_id == rule_id]
    if links:
        url = links[0].url
        note = None
        if rule.last_known and url != rule.last_known:
            note = (
                f"{source.id} links {url} but registry.py last_known is {rule.last_known}: "
                "update last_known, or the next blocked run reads the old file"
            )
        return url, note
    if not html and rule.last_known:
        return rule.last_known, (
            f"read the last known {rule_id} PDF URL ({rule.last_known}) because the page "
            "could not be fetched. A schedule posted under a new file name would be missed: "
            "open the page in a browser now and then to check."
        )
    raise LookupError(f"no {rule_id!r} PDF link on {source.id}")
