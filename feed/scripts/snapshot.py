"""Save every source (and the PDFs it links to) under fixtures/<date>/.

Usage: uv run python scripts/snapshot.py [--out fixtures] [--date YYYY-MM-DD]

One request per page, descriptive User-Agent, robots.txt respected, one retry with
backoff. Failures are recorded in manifest.json instead of stopping the run, so a
GitHub Actions run still uploads whatever it could reach.

Saved pages have Google API keys blanked out (see redact_keys). The manifest's bytes
and sha256 still describe what the server sent; `redacted_keys` counts the changes.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import sys
from datetime import UTC, datetime
from pathlib import Path
from urllib.parse import unquote, urlsplit
from zoneinfo import ZoneInfo

import httpx

from shinnyfeed import TIMEZONE, USER_AGENT
from shinnyfeed.http import Fetcher, make_client, write_atomic
from shinnyfeed.sources.links import FoundLink, find_pdf_links
from shinnyfeed.sources.registry import SOURCES, Source

FEED_DIR = Path(__file__).resolve().parent.parent

# City pages embed their own Google Maps browser keys. They're public (every visitor's
# browser loads them) and not ours, but GitHub's secret scanning flags them in fixtures.
GOOGLE_API_KEY = re.compile(rb"AIza[0-9A-Za-z_-]{35}")
REDACTED_KEY = b"REDACTED_GOOGLE_API_KEY"


def redact_keys(content: bytes) -> tuple[bytes, int]:
    """Blank out Google API keys in a saved page. Returns the new bytes and the count."""
    return GOOGLE_API_KEY.subn(REDACTED_KEY, content)


def safe_name(url: str, default: str) -> str:
    name = unquote(Path(urlsplit(url).path).name) or default
    name = re.sub(r"[^A-Za-z0-9._-]+", "_", name).strip("_")
    return name or default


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
    path = folder / ("page.json" if source.kind == "json" else "page.html")
    redacted = 0
    if ok:  # error pages (404s, Cloudflare challenges) are recorded, not saved
        content, redacted = redact_keys(resp.content)
        write_atomic(path, content)
    entries.append(
        record(
            source.id,
            source.url,
            resp,
            path if ok else None,
            root,
            error=None if ok else "non-200",
            redacted_keys=redacted or None,
        )
    )
    if not source.pdf_links:
        return entries
    if ok:
        links = find_pdf_links(source, resp.text, str(resp.url))
    else:  # blocked page: still save the PDFs we know, so runners show whether they answer
        links = [
            FoundLink(rule.id, rule.last_known, "(last known URL, page not fetched)", rule.download)
            for rule in source.pdf_links
            if rule.last_known
        ]
    entries.extend(snapshot_pdfs(fetcher, source, links, folder, root))
    return entries


def snapshot_pdfs(
    fetcher: Fetcher, source: Source, links: list[FoundLink], folder: Path, root: Path
) -> list[dict]:
    entries: list[dict] = []
    for link in links:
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
    with make_client() as client:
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
