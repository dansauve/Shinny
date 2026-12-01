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


def find_pdf_links(source: Source, html: str, base_url: str) -> list[FoundLink]:
    """Match PDF links on a parent page by link text. Deduped by URL, first rule wins."""
    tree = HTMLParser(html)
    seen: dict[str, FoundLink] = {}
    for a in tree.css("a[href]"):
        href = (a.attributes.get("href") or "").strip()
        if not href:
            continue
        url = urljoin(base_url, href)
        if not urlsplit(url).path.lower().endswith(".pdf"):
            continue
        text = re.sub(r"\s+", " ", a.text(separator=" ")).strip()
        for rule in source.pdf_links:
            if rule.text.search(text) and url not in seen:
                seen[url] = FoundLink(rule.id, url, text, rule.download)
                break
    return list(seen.values())
