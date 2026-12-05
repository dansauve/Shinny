"""Build feed.json: fetch, parse, validate, keep last good data, write.

    uv run python -m shinnyfeed.build --out public/v1/feed.json
    uv run python -m shinnyfeed.build --today 2026-12-01 \
        --offline fixtures/2026-12-01 fixtures/2026-12-02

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
import re
import sys
import tempfile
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
from shinnyfeed.schedule_run import PdfFetch, entry_dump, run_schedules, today_notices
from shinnyfeed.sources.base import Context, LogicalSource
from shinnyfeed.sources.links import resolve_pdf
from shinnyfeed.sources.registry import by_id
from shinnyfeed.sources.status import STATUS_SOURCES
from shinnyfeed.validate import ValidationError, check_feed, check_records, check_status_result

FEED_DIR = Path(__file__).resolve().parent.parent
STATE_REFRESH = timedelta(hours=6)  # rewrite state at least this often even if unchanged


class NotModified(Exception):
    """Every page of a source answered 304: reuse its last good records."""


# ---------- page loading ----------


class OfflinePages:
    """Pages from one or more fixtures folders, via their manifests.

    A later folder's entries replace an earlier one's, so a partial snapshot
    (`snapshot.py --only ...`) can sit on top of a full one.
    """

    def __init__(self, *folders: Path):
        self.files: dict[str, Path] = {}
        self.pdfs: dict[tuple[str, str], tuple[Path, str]] = {}
        for folder in folders:
            manifest = json.loads((folder / "manifest.json").read_text(encoding="utf-8"))
            for e in manifest["entries"]:
                if not e.get("file"):
                    continue
                if e["file"].endswith(("page.html", "page.json")):
                    self.files[e["source_id"]] = folder / e["file"]
                elif e.get("pdf_rule"):
                    self.pdfs[(e["source_id"], e["pdf_rule"])] = (folder / e["file"], e["url"])

    def page(self, page_id: str) -> tuple[str, str]:
        path = self.files.get(page_id)
        if path is None or not path.exists():
            raise FileNotFoundError(f"no fixture for {page_id}")
        return path.read_text(encoding="utf-8"), by_id(page_id).url

    def pdf(self, page_id, rule, html, page_url, validators) -> PdfFetch:
        """Discover the link on the saved page, then read the saved PDF for it."""
        url, note = resolve_pdf(by_id(page_id), rule, html, page_url)
        saved = self.pdfs.get((page_id, rule))
        if saved is None or not saved[0].exists():
            raise FileNotFoundError(f"no fixture PDF for {page_id}/{rule}")
        path = saved[0]
        sha = hashlib.sha256(path.read_bytes()).hexdigest()
        return PdfFetch(path, url, sha, note=note)

    def load(self, source: LogicalSource, validators: dict) -> tuple[dict[str, str], dict]:
        pages = {}
        for page_id in source.pages:
            path = self.files.get(page_id)
            if path is None or not path.exists():
                raise FileNotFoundError(f"no fixture for {page_id}")
            pages[page_id] = path.read_text(encoding="utf-8")
        return pages, {}


class LivePages:
    def __init__(self, fetcher: Fetcher, tmp: Path | None = None):
        self.fetcher = fetcher
        self.cache: dict[str, tuple[str, str]] = {}
        self.tmp = tmp or Path(tempfile.mkdtemp(prefix="shinnyfeed-"))

    def page(self, page_id: str) -> tuple[str, str]:
        """One request per page per run, shared by status and schedule sources."""
        if page_id not in self.cache:
            url = by_id(page_id).url
            if not self.fetcher.allowed(url):
                raise PermissionError(f"robots.txt disallows {url}")
            resp = self.fetcher.get(url)
            _raise_for(resp, url)
            self.cache[page_id] = (resp.text, str(resp.url))
        return self.cache[page_id]

    def pdf(self, page_id, rule, html, page_url, validators) -> PdfFetch:
        url, note = resolve_pdf(by_id(page_id), rule, html, page_url)
        if not self.fetcher.allowed(url):
            raise PermissionError(f"robots.txt disallows {url}")
        v = (validators or {}).get(url, {})
        resp = self.fetcher.get(url, v.get("etag"), v.get("lastModified"))
        if resp.status_code == 304:
            return PdfFetch(None, url, None, validators or {}, note)
        _raise_for(resp, url)
        path = self.tmp / f"{page_id}-{rule}.pdf"
        path.write_bytes(resp.content)
        new_v = {url: {"etag": resp.headers.get("etag"),
                       "lastModified": resp.headers.get("last-modified")}}  # fmt: skip
        return PdfFetch(path, url, hashlib.sha256(resp.content).hexdigest(), new_v, note)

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
            _raise_for(resp, url)
            pages[page_id] = resp.text
            self.cache[page_id] = (resp.text, str(resp.url))
            new_validators[page_id] = {
                "etag": resp.headers.get("etag"),
                "lastModified": resp.headers.get("last-modified"),
            }
        return pages, new_validators


def _raise_for(resp: httpx.Response, url: str) -> None:
    if resp.status_code != 200:
        note = " (cloudflare challenge)" if resp.headers.get("cf-mitigated") else ""
        raise httpx.HTTPStatusError(
            f"HTTP {resp.status_code}{note} for {url}", request=resp.request, response=resp
        )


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
        status = [s.dump() for s in result.status]
        check_records("status", status)
    except NotModified:
        if not prev.get("status"):
            # Validators without records: drop them, so the next run asks for the whole page
            # instead of getting 304 forever.
            entry.ok = False
            entry.error = "NotModified: 304 but no last good records in state"
            return SourceRun(entry, [], [], 0), {k: v for k, v in prev.items() if k != "validators"}
        status = [{**s, "observedAt": ctx.observed_at, "stale": False} for s in prev["status"]]
        entry.last_success_at = now_iso
        run = SourceRun(entry, status, ["not modified (304): reused last good"], len(status))
        return run, {**prev, "lastSuccessAt": now_iso}
    except Exception as exc:  # noqa: BLE001 - any failure keeps last good data
        entry.ok = False
        entry.error = f"{type(exc).__name__}: {exc}"[:500]
        stale = [{**s, "stale": True} for s in prev.get("status", [])]
        return SourceRun(entry, stale, [], len(stale)), prev

    entry.last_success_at = now_iso
    new_state = {
        "lastSuccessAt": now_iso,
        "fingerprint": fingerprint(status),
        "validators": validators or prev.get("validators", {}),
        "status": status,
    }
    return SourceRun(entry, status, result.warnings, len(status)), new_state


def assemble(
    catalogue: Catalogue, runs: list[SourceRun], schedule_runs: list, now_iso: str, today: date
) -> dict:
    sessions = sorted(
        (s.dump() for r in schedule_runs for s in r.result.sessions),
        key=lambda s: (s["start"], s["facilityId"]),
    )
    return {
        "version": 1,
        "generatedAt": now_iso,
        "timezone": TIMEZONE,
        "sources": [r.entry.dump() for r in runs] + [entry_dump(r) for r in schedule_runs],
        "facilities": [f.dump() for f in catalogue.facilities],
        "status": [s for r in runs for s in r.status],
        "sessions": sessions,
        "notices": today_notices(schedule_runs, today),
        "family": {"favourites": list(catalogue.favourites)},
    }


def state_changed(old: dict, new: dict, now: datetime) -> bool:
    for sid, src in new["sources"].items():
        before = old["sources"].get(sid, {})
        if src.get("fingerprint") != before.get("fingerprint"):
            return True
        if src.get("validators") != before.get("validators"):
            return True
        if src.get("lastAttemptAt") != before.get("lastAttemptAt"):
            return True  # schedule sources: twice a day, keeps the cadence across runs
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
    schedules: bool = True,
    force_schedules: bool = False,
) -> tuple[dict, dict, list]:
    """Returns (feed, new state, runs): status runs first, then schedule runs."""
    now_iso = iso_utc(now)
    ctx = Context(today=today, observed_at=now_iso, catalogue=catalogue)
    runs, new_state = [], {"version": 1, "sources": {}}
    for source in sources:
        run, src_state = run_source(source, loader, ctx, state, now_iso)
        runs.append(run)
        if src_state:
            new_state["sources"][source.id] = src_state

    schedule_runs = []
    if schedules:
        states = {s["facilityId"]: s["state"] for r in runs for s in r.status if not s["stale"]}
        sctx = Context(today=today, observed_at=now_iso, catalogue=catalogue, states=states)
        schedule_runs, sched_state = run_schedules(
            loader, sctx, state, now, now_iso, force=force_schedules
        )
        new_state["sources"].update(sched_state)

    feed = assemble(catalogue, runs, schedule_runs, now_iso, today)
    check_feed(feed)
    return feed, new_state, runs + schedule_runs


def in_hours(now: datetime, spec: str) -> bool:
    start, end = (int(x) for x in spec.split("-"))
    hour = now.astimezone(ZoneInfo(TIMEZONE)).hour
    return start <= hour < end


# Warnings that are the build working as designed. Everything else needs a person: a city
# page that changed under a rule, an unknown label, a blocked page, a failed source.
ROUTINE = re.compile(
    r"^not due: reused last good document$|^not modified \(304\): reused last good$"
    r"|^PDF unchanged: reused last parse$|replaced \d+ \S+ sessions$|fixed meridiem typo"
    r"|dropped \d+ sessions another source has$"
    r"|: weekly schedule not published$"
)


def attention(runs: list) -> list[tuple[str, str]]:
    """(source id, text) for each failed source and each warning that isn't routine."""
    items = []
    for r in runs:
        if not r.entry.ok:
            items.append((r.entry.id, f"failed: {r.entry.error}"))
        items += [(r.entry.id, w) for w in r.warnings if not ROUTINE.search(w)]
    return items


def _escape(text: str, prop: bool = False) -> str:
    out = text.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")
    return out.replace(":", "%3A").replace(",", "%2C") if prop else out


def github_annotations(items: list[tuple[str, str]]) -> None:
    """Each attention item as a warning on the Actions run page, plus a table in its summary,
    so a changed city page is seen there and not only in build-log.json."""
    if not os.environ.get("GITHUB_ACTIONS"):
        return
    for sid, text in items:
        print(f"::warning title={_escape(sid, prop=True)}::{_escape(text)}")
    path = os.environ.get("GITHUB_STEP_SUMMARY")
    if path and items:
        with open(path, "a", encoding="utf-8") as fh:
            fh.write("### Needs a look\n\n| source | note |\n|---|---|\n")
            for sid, text in items:
                fh.write(f"| {sid} | {text.replace('|', '/')} |\n")


def github_output(key: str, value: str) -> None:
    path = os.environ.get("GITHUB_OUTPUT")
    if path:
        with open(path, "a", encoding="utf-8") as fh:
            fh.write(f"{key}={value}\n")


def main(argv: list[str] | None = None) -> int:
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawTextHelpFormatter)
    p.add_argument("--out", type=Path, default=FEED_DIR / "public" / "v1" / "feed.json")
    p.add_argument(
        "--offline",
        type=Path,
        nargs="+",
        help="fixtures/<date> folder(s); no network. Later folders replace earlier pages",
    )
    p.add_argument("--today", type=date.fromisoformat, help="freeze the date (Toronto)")
    p.add_argument("--now", type=datetime.fromisoformat, help="freeze the clock (ISO, with offset)")
    p.add_argument("--state", type=Path, default=FEED_DIR / "state" / "last_good.json")
    p.add_argument("--hours", help="only run between these Toronto hours, e.g. 6-23")
    p.add_argument(
        "--force-schedules", action="store_true", help="read schedules now, ignore the cadence"
    )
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
        loader = OfflinePages(*args.offline)
        feed, new_state, runs = build(catalogue, loader, now, today, state, force_schedules=True)
    else:
        with make_client() as client, tempfile.TemporaryDirectory() as tmp:
            loader = LivePages(Fetcher(client), Path(tmp))
            feed, new_state, runs = build(
                catalogue, loader, now, today, state, force_schedules=args.force_schedules
            )

    data = (json.dumps(feed, indent=2, ensure_ascii=False) + "\n").encode()
    write_atomic(args.out, data)
    items = attention(runs)
    log = {
        "generatedAt": feed["generatedAt"],
        "attention": [{"source": sid, "note": text} for sid, text in items],
        "sources": [
            {
                "id": r.entry.id,
                "ok": r.entry.ok,
                "records": r.count,
                "stale": not r.entry.ok,
                "error": r.entry.error,
                "warnings": r.warnings,
                **({"llmUsage": r.llm_usage} if getattr(r, "llm_usage", None) else {}),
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
    print(
        f"wrote {args.out} ({len(feed['facilities'])} facilities, {len(feed['status'])} status, "
        f"{len(feed['sessions'])} sessions, {len(feed['notices'])} notices)"
    )
    github_annotations(items)
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except ValidationError as exc:
        print(f"feed not written: {exc}", file=sys.stderr)
        sys.exit(1)
