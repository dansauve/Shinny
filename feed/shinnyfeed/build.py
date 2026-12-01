"""Build feed.json: fetch, parse, validate, keep last good data, write.

    uv run python -m shinnyfeed.build --out public/v1/feed.json
    uv run python -m shinnyfeed.build --offline fixtures/2026-12-01 --today 2026-12-01

A source that fails (fetch, parse or validation) never breaks the feed: it is published
with `ok: false`, its last good records come back with `stale: true`, and the rest of the
feed is built as usual. The feed itself is validated before it is written; if that fails,
nothing is written and the command exits non-zero, so Pages keeps the previous deploy.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
from dataclasses import dataclass, field
from datetime import UTC, date, datetime, timedelta
from pathlib import Path
from zoneinfo import ZoneInfo

import httpx

from shinnyfeed import TIMEZONE
from shinnyfeed.catalogue import Catalogue, load
from shinnyfeed.dates import iso_utc
from shinnyfeed.http import Fetcher, make_client, write_atomic
from shinnyfeed.models import SourceEntry
from shinnyfeed.sources.base import Context, LogicalSource
from shinnyfeed.sources.registry import by_id
from shinnyfeed.sources.status import STATUS_SOURCES
from shinnyfeed.validate import ValidationError, check_feed, check_status_result

FEED_DIR = Path(__file__).resolve().parent.parent
STATE_REFRESH = timedelta(hours=6)  # rewrite state at least this often even if unchanged


class NotModified(Exception):
    """Every page of a source answered 304: reuse its last good records."""


# ---------- page loading ----------


class OfflinePages:
    """Pages from a fixtures folder, via its manifest."""

    def __init__(self, folder: Path):
        self.folder = folder
        manifest = json.loads((folder / "manifest.json").read_text(encoding="utf-8"))
        self.files = {
            e["source_id"]: folder / e["file"]
            for e in manifest["entries"]
            if e.get("file") and e["file"].endswith("page.html")
        }

    def load(self, source: LogicalSource, validators: dict) -> tuple[dict[str, str], dict]:
        pages = {}
        for page_id in source.pages:
            path = self.files.get(page_id)
            if path is None or not path.exists():
                raise FileNotFoundError(f"no fixture for {page_id}")
            pages[page_id] = path.read_text(encoding="utf-8")
        return pages, {}


class LivePages:
    def __init__(self, fetcher: Fetcher):
        self.fetcher = fetcher

    def load(self, source: LogicalSource, validators: dict) -> tuple[dict[str, str], dict]:
        pages, new_validators = {}, {}
        single = len(source.pages) == 1  # conditional GET only when one page is the whole source
        for page_id in source.pages:
            url = by_id(page_id).url
            if not self.fetcher.allowed(url):
                raise PermissionError(f"robots.txt disallows {url}")
            v = validators.get(page_id, {}) if single else {}
            resp = self.fetcher.get(url, v.get("etag"), v.get("lastModified"))
            if resp.status_code == 304 and single:
                raise NotModified(page_id)
            if resp.status_code != 200:
                note = " (cloudflare challenge)" if resp.headers.get("cf-mitigated") else ""
                raise httpx.HTTPStatusError(
                    f"HTTP {resp.status_code}{note} for {url}", request=resp.request, response=resp
                )
            pages[page_id] = resp.text
            new_validators[page_id] = {
                "etag": resp.headers.get("etag"),
                "lastModified": resp.headers.get("last-modified"),
            }
        return pages, new_validators


# ---------- state ----------


def load_state(path: Path) -> dict:
    if path.exists():
        return json.loads(path.read_text(encoding="utf-8"))
    return {"version": 1, "sources": {}}


def fingerprint(status: list[dict]) -> str:
    """Hash of what matters in a source's records (not observedAt / stale)."""
    core = [
        {k: v for k, v in s.items() if k not in ("observedAt", "stale")}
        for s in sorted(status, key=lambda s: s["facilityId"])
    ]
    return hashlib.sha256(json.dumps(core, sort_keys=True).encode()).hexdigest()[:16]


# ---------- build ----------


@dataclass
class SourceRun:
    entry: SourceEntry
    status: list[dict]
    warnings: list[str] = field(default_factory=list)
    count: int = 0


def run_source(
    source: LogicalSource, loader, ctx: Context, state: dict, now_iso: str
) -> tuple[SourceRun, dict]:
    """Returns the published entry/records and this source's new state."""
    prev = state["sources"].get(source.id, {})
    entry = SourceEntry(
        id=source.id,
        url=source.url,
        kind=source.kind,
        ok=True,
        fetched_at=now_iso,
        last_success_at=prev.get("lastSuccessAt"),
        error=None,
    )
    expected = set(ctx.catalogue.by_match(source.matcher).values())
    try:
        pages, validators = loader.load(source, prev.get("validators", {}))
        result = source.parse(pages, ctx)
        check_status_result(result, expected)
    except NotModified:
        status = [{**s, "observedAt": ctx.observed_at, "stale": False} for s in prev["status"]]
        entry.last_success_at = now_iso
        run = SourceRun(entry, status, ["not modified (304): reused last good"], len(status))
        return run, {**prev, "lastSuccessAt": now_iso}
    except Exception as exc:  # noqa: BLE001 - any failure keeps last good data
        entry.ok = False
        entry.error = f"{type(exc).__name__}: {exc}"[:500]
        stale = [{**s, "stale": True} for s in prev.get("status", [])]
        return SourceRun(entry, stale, [], len(stale)), prev

    status = [s.dump() for s in result.status]
    entry.last_success_at = now_iso
    new_state = {
        "lastSuccessAt": now_iso,
        "fingerprint": fingerprint(status),
        "validators": validators or prev.get("validators", {}),
        "status": status,
    }
    return SourceRun(entry, status, result.warnings, len(status)), new_state


def assemble(catalogue: Catalogue, runs: list[SourceRun], now_iso: str) -> dict:
    return {
        "version": 1,
        "generatedAt": now_iso,
        "timezone": TIMEZONE,
        "sources": [r.entry.dump() for r in runs],
        "facilities": [f.dump() for f in catalogue.facilities],
        "status": [s for r in runs for s in r.status],
        "sessions": [],
        "notices": [],
        "family": {"favourites": list(catalogue.favourites)},
    }


def state_changed(old: dict, new: dict, now: datetime) -> bool:
    for sid, src in new["sources"].items():
        before = old["sources"].get(sid, {})
        if src.get("fingerprint") != before.get("fingerprint"):
            return True
        if src.get("validators") != before.get("validators"):
            return True
        last = before.get("lastSuccessAt")
        if src.get("lastSuccessAt") and (
            last is None
            or now - datetime.fromisoformat(last.replace("Z", "+00:00")) > STATE_REFRESH
        ):
            return True
    return False


def build(
    catalogue: Catalogue,
    loader,
    now: datetime,
    today: date,
    state: dict,
    sources: tuple[LogicalSource, ...] = STATUS_SOURCES,
) -> tuple[dict, dict, list[SourceRun]]:
    now_iso = iso_utc(now)
    ctx = Context(today=today, observed_at=now_iso, catalogue=catalogue)
    runs, new_state = [], {"version": 1, "sources": {}}
    for source in sources:
        run, src_state = run_source(source, loader, ctx, state, now_iso)
        runs.append(run)
        if src_state:
            new_state["sources"][source.id] = src_state
    feed = assemble(catalogue, runs, now_iso)
    check_feed(feed)
    return feed, new_state, runs


def in_hours(now: datetime, spec: str) -> bool:
    start, end = (int(x) for x in spec.split("-"))
    hour = now.astimezone(ZoneInfo(TIMEZONE)).hour
    return start <= hour < end


def github_output(key: str, value: str) -> None:
    path = os.environ.get("GITHUB_OUTPUT")
    if path:
        with open(path, "a", encoding="utf-8") as fh:
            fh.write(f"{key}={value}\n")


def main(argv: list[str] | None = None) -> int:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    p.add_argument("--out", type=Path, default=FEED_DIR / "public" / "v1" / "feed.json")
    p.add_argument("--offline", type=Path, help="fixtures/<date> folder; no network")
    p.add_argument("--today", type=date.fromisoformat, help="freeze the date (Toronto)")
    p.add_argument("--now", type=datetime.fromisoformat, help="freeze the clock (ISO, with offset)")
    p.add_argument("--state", type=Path, default=FEED_DIR / "state" / "last_good.json")
    p.add_argument("--hours", help="only run between these Toronto hours, e.g. 6-23")
    args = p.parse_args(argv)

    now = args.now or datetime.now(UTC)
    if args.today and not args.now:
        now = datetime.combine(args.today, datetime.min.time(), ZoneInfo(TIMEZONE)).replace(hour=12)
    today = args.today or now.astimezone(ZoneInfo(TIMEZONE)).date()

    if args.hours and not in_hours(now, args.hours):
        print(f"outside {args.hours} Toronto time, skipping")
        github_output("skip", "true")
        return 0
    github_output("skip", "false")

    catalogue = load()
    state = load_state(args.state)
    if args.offline:
        feed, new_state, runs = build(catalogue, OfflinePages(args.offline), now, today, state)
    else:
        with make_client() as client:
            feed, new_state, runs = build(catalogue, LivePages(Fetcher(client)), now, today, state)

    data = (json.dumps(feed, indent=2, ensure_ascii=False) + "\n").encode()
    write_atomic(args.out, data)
    log = {
        "generatedAt": feed["generatedAt"],
        "sources": [
            {
                "id": r.entry.id,
                "ok": r.entry.ok,
                "records": r.count,
                "stale": not r.entry.ok,
                "error": r.entry.error,
                "warnings": r.warnings,
            }
            for r in runs
        ],
    }
    write_atomic(args.out.parent / "build-log.json", (json.dumps(log, indent=2) + "\n").encode())

    if state_changed(state, new_state, now):
        write_atomic(
            args.state, (json.dumps(new_state, indent=2, ensure_ascii=False) + "\n").encode()
        )
        print(f"state updated: {args.state}")

    for r in runs:
        flag = "ok   " if r.entry.ok else "STALE"
        print(f"{flag} {r.entry.id:<32} {r.count:>3} records  {r.entry.error or ''}")
        for w in r.warnings:
            print(f"      warning: {w}")
    print(f"wrote {args.out} ({len(feed['facilities'])} facilities, {len(feed['status'])} status)")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except ValidationError as exc:
        print(f"feed not written: {exc}", file=sys.stderr)
        sys.exit(1)
