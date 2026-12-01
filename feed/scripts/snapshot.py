"""Save every source (and the PDFs it links to) under fixtures/<date>/.

Usage: uv run python scripts/snapshot.py [--out fixtures] [--date YYYY-MM-DD]

One request per page, descriptive User-Agent, robots.txt respected, one retry with
backoff. Failures are recorded in manifest.json instead of stopping the run, so a
GitHub Actions run still uploads whatever it could reach.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import sys
import time
from dataclasses import dataclass
from datetime import UTC, datetime
from pathlib import Path
from urllib.parse import unquote, urljoin, urlsplit
from urllib.robotparser import RobotFileParser
from zoneinfo import ZoneInfo

import httpx
from selectolax.lexbor import LexborHTMLParser as HTMLParser

from shinnyfeed import TIMEZONE, USER_AGENT
from shinnyfeed.sources.registry import SOURCES, Source

FEED_DIR = Path(__file__).resolve().parent.parent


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


class Fetcher:
    def __init__(self, client: httpx.Client):
        self.client = client
        self._robots: dict[str, RobotFileParser | None] = {}

    def allowed(self, url: str) -> bool:
        parts = urlsplit(url)
        origin = f"{parts.scheme}://{parts.netloc}"
        if origin not in self._robots:
            parser: RobotFileParser | None = RobotFileParser()
            try:
                resp = self.client.get(f"{origin}/robots.txt")
                if resp.status_code == 200:
                    parser.parse(resp.text.splitlines())
                else:
                    parser = None  # no robots.txt (or blocked): treat as allowed
            except httpx.HTTPError:
                parser = None
            self._robots[origin] = parser
        parser = self._robots[origin]
        return parser is None or parser.can_fetch(USER_AGENT, url)

    def get(self, url: str) -> httpx.Response:
        last_exc: Exception | None = None
        for attempt in range(2):
            try:
                resp = self.client.get(url)
                if resp.status_code < 500:
                    return resp
            except httpx.HTTPError as exc:
                last_exc = exc
            time.sleep(2 * (attempt + 1))
        if last_exc:
            raise last_exc
        return resp


def safe_name(url: str, default: str) -> str:
    name = unquote(Path(urlsplit(url).path).name) or default
    name = re.sub(r"[^A-Za-z0-9._-]+", "_", name).strip("_")
    return name or default


def write_atomic(path: Path, data: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_bytes(data)
    os.replace(tmp, path)


def record(
    source_id: str, url: str, resp: httpx.Response | None, path: Path | None, root: Path, **extra
) -> dict:
    entry: dict = {"source_id": source_id, "url": url}
    if resp is not None:
        entry |= {
            "final_url": str(resp.url),
            "status": resp.status_code,
            "content_type": resp.headers.get("content-type"),
            "bytes": len(resp.content),
            "sha256": hashlib.sha256(resp.content).hexdigest(),
            "etag": resp.headers.get("etag"),
            "last_modified": resp.headers.get("last-modified"),
        }
        if resp.headers.get("cf-mitigated"):
            entry["blocked"] = f"cloudflare {resp.headers['cf-mitigated']}"
    if path is not None:
        entry["file"] = str(path.relative_to(root))
    entry["fetched_at"] = datetime.now(UTC).isoformat(timespec="seconds")
    entry |= {k: v for k, v in extra.items() if v is not None}
    return entry


def snapshot_source(fetcher: Fetcher, source: Source, root: Path) -> list[dict]:
    entries: list[dict] = []
    folder = root / source.id
    if not fetcher.allowed(source.url):
        return [record(source.id, source.url, None, None, root, error="disallowed by robots.txt")]
    try:
        resp = fetcher.get(source.url)
    except httpx.HTTPError as exc:
        return [record(source.id, source.url, None, None, root, error=repr(exc))]

    ok = resp.status_code == 200
    path = folder / "page.html"
    if ok:  # error pages (404s, Cloudflare challenges) are recorded, not saved
        write_atomic(path, resp.content)
    entries.append(
        record(
            source.id, source.url, resp, path if ok else None, root, error=None if ok else "non-200"
        )
    )
    if not ok or not source.pdf_links:
        return entries

    for link in find_pdf_links(source, resp.text, str(resp.url)):
        if not link.download:
            entries.append(
                record(
                    source.id,
                    link.url,
                    None,
                    None,
                    root,
                    pdf_rule=link.rule_id,
                    link_text=link.text,
                    note="link only, not downloaded",
                )
            )
            continue
        if not fetcher.allowed(link.url):
            entries.append(
                record(
                    source.id,
                    link.url,
                    None,
                    None,
                    root,
                    pdf_rule=link.rule_id,
                    link_text=link.text,
                    error="disallowed by robots.txt",
                )
            )
            continue
        try:
            pdf = fetcher.get(link.url)
        except httpx.HTTPError as exc:
            entries.append(
                record(
                    source.id, link.url, None, None, root, pdf_rule=link.rule_id, error=repr(exc)
                )
            )
            continue
        pdf_ok = pdf.status_code == 200
        pdf_path = folder / f"{link.rule_id}__{safe_name(link.url, 'file.pdf')}"
        if pdf_ok:
            write_atomic(pdf_path, pdf.content)
        entries.append(
            record(
                source.id,
                link.url,
                pdf,
                pdf_path if pdf_ok else None,
                root,
                pdf_rule=link.rule_id,
                link_text=link.text,
                error=None if pdf_ok else "non-200",
            )
        )
    return entries


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=FEED_DIR / "fixtures")
    parser.add_argument("--date", default=datetime.now(ZoneInfo(TIMEZONE)).date().isoformat())
    parser.add_argument("--only", nargs="*", help="source ids to fetch (default: all)")
    args = parser.parse_args(argv)

    root = args.out / args.date
    root.mkdir(parents=True, exist_ok=True)
    sources = [s for s in SOURCES if not args.only or s.id in args.only]

    entries: list[dict] = []
    headers = {"User-Agent": USER_AGENT, "Accept-Language": "en-CA,en;q=0.9,fr-CA;q=0.8"}
    with httpx.Client(headers=headers, timeout=30, follow_redirects=True) as client:
        fetcher = Fetcher(client)
        for source in sources:
            entries.extend(snapshot_source(fetcher, source, root))

    all_entries = entries
    manifest_path = root / "manifest.json"
    if args.only and manifest_path.exists():  # partial run: keep the other sources' entries
        fetched = {s.id for s in sources}
        kept = json.loads(manifest_path.read_text())["entries"]
        all_entries = [e for e in kept if e["source_id"] not in fetched] + entries
    manifest = {
        "date": args.date,
        "user_agent": USER_AGENT,
        "runner": os.environ.get("GITHUB_ACTIONS") and "github-actions" or "local",
        "entries": all_entries,
    }
    write_atomic(root / "manifest.json", (json.dumps(manifest, indent=2) + "\n").encode())

    for e in entries:
        status = e.get("status", "-")
        flag = e.get("blocked") or e.get("error") or ""
        print(f"{status!s:>4}  {e['source_id']:<32} {e.get('file', e['url'])}  {flag}")
    failed = [e for e in entries if e.get("error")]
    print(
        f"\n{len(entries)} fetched, {len(failed)} with problems. Manifest: {root / 'manifest.json'}"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
