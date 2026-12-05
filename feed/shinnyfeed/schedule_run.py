"""Run schedule sources for one build: cadence, PDF hash reuse, LLM fallback, stale handling."""

from __future__ import annotations

import hashlib
import json
from dataclasses import dataclass, field
from datetime import date, datetime, timedelta
from pathlib import Path

from shinnyfeed import taxonomy
from shinnyfeed.models import ScheduleResult, Session, SourceEntry
from shinnyfeed.pdf import llm
from shinnyfeed.sessions import build_sessions
from shinnyfeed.sources.base import Context
from shinnyfeed.sources.registry import by_id
from shinnyfeed.sources.schedules import (
    SCHEDULE_SOURCES,
    Input,
    ScheduleSource,
    apply_overrides,
    drop_duplicates,
)
from shinnyfeed.validate import check_schedule_records, check_sessions

SCHEDULE_EVERY = timedelta(hours=11)  # twice a day under the 30-minute status cron


@dataclass
class PdfFetch:
    path: Path | None  # None when the server answered 304
    url: str
    sha256: str | None
    validators: dict = field(default_factory=dict)
    note: str | None = None  # for the build log, e.g. "read the last known PDF URL"


@dataclass
class ScheduleRun:
    entry: SourceEntry
    result: ScheduleResult
    warnings: list[str] = field(default_factory=list)
    llm_usage: dict | None = None
    sha256: str | None = None

    @property
    def count(self) -> int:
        return len(self.result.sessions)


def doc_fingerprint(doc: dict | None) -> str | None:
    if doc is None:
        return None
    return hashlib.sha256(json.dumps(doc, sort_keys=True).encode()).hexdigest()[:16]


def validate_doc(doc: dict) -> None:
    """Dated documents are validated whole, not only the part inside today's window."""
    if "sessions" in doc:
        result = ScheduleResult(sessions=[Session.model_validate(s) for s in doc["sessions"]])
        check_sessions(result, doc.get("validFrom"), doc.get("validTo"))


def _llm_doc(src: ScheduleSource, inp: Input, ctx: Context) -> tuple[dict, dict]:
    pdf = inp.pdf_path.read_bytes()
    res = llm.extract(pdf, inp.sha256, src.llm_facility, ctx.today)
    if res.template:
        doc = {
            "title": "",
            "cells": [[wd, f"{a:%H:%M}", f"{b:%H:%M}", label] for wd, a, b, label in res.template],
            "validFrom": None,
            "validTo": None,
            "pdfUrl": inp.pdf_url,
            "method": "llm",
        }
    else:
        days = sorted(s.day for s in res.slots)
        result = ScheduleResult(
            valid_from=days[0].isoformat() if days else None,
            valid_to=days[-1].isoformat() if days else None,
        )
        build_sessions(res.slots, src.facility_ids[0], src.id, "llm", result)
        doc = {
            "validFrom": result.valid_from,
            "validTo": result.valid_to,
            "sessions": [s.dump() for s in result.sessions],
            "notices": [],
            "warnings": result.warnings,
        }
    return doc, {**res.usage, "cached": res.cached}


def _read(src: ScheduleSource, loader, ctx: Context, prev: dict) -> tuple[dict, dict, list, dict]:
    """Returns (doc, source-state updates, warnings, llm usage)."""
    warnings: list[str] = []
    try:
        html, page_url = loader.page(src.page)
    except Exception as exc:
        if not src.page_optional:
            raise
        html, page_url = "", by_id(src.page).url
        warnings.append(f"page not fetched ({type(exc).__name__}: {str(exc)[:120]})")
    updates: dict = {"url": page_url}
    if src.pdf_rule is None:
        doc = src.read(Input(html=html, page_url=page_url), ctx)
        return doc, updates, warnings, {}

    # Some documents keep classified sessions, so a parse made under another taxonomy is redone,
    # from the whole PDF: no validators, so the server can't answer 304.
    same_taxonomy = prev.get("taxonomy") == taxonomy.fingerprint()
    validators = prev.get("validators") if same_taxonomy else None
    fetched: PdfFetch = loader.pdf(src.page, src.pdf_rule, html, page_url, validators)
    if fetched.note:
        warnings.append(fetched.note)
    updates.update(url=fetched.url, validators=fetched.validators or prev.get("validators", {}))
    updates["taxonomy"] = taxonomy.fingerprint()
    same_pdf = fetched.path is None or (fetched.sha256 and fetched.sha256 == prev.get("sha256"))
    if same_pdf and same_taxonomy and prev.get("doc") and prev.get("url") == fetched.url:
        updates["sha256"] = prev.get("sha256")
        return prev["doc"], updates, [*warnings, "PDF unchanged: reused last parse"], {}
    if fetched.path is None:  # 304 but nothing cached
        raise RuntimeError("PDF not modified but no previous parse in state")
    updates["sha256"] = fetched.sha256
    inp = Input(html, page_url, fetched.path, fetched.url, fetched.sha256)
    try:
        doc = src.read(inp, ctx)
        validate_doc(doc)
        return doc, updates, warnings, {}
    except Exception as exc:
        if not (src.llm_facility and llm.enabled()):
            raise
        warnings.append(f"coordinate reader failed ({type(exc).__name__}: {exc}); used LLM")
        doc, usage = _llm_doc(src, inp, ctx)
        return doc, updates, warnings, usage


def run_schedules(
    loader,
    ctx: Context,
    state: dict,
    now: datetime,
    now_iso: str,
    force: bool,
    sources: tuple[ScheduleSource, ...] = SCHEDULE_SOURCES,
) -> tuple[list[ScheduleRun], dict]:
    runs: dict[str, ScheduleRun] = {}
    new_state: dict = {}
    for src in sources:
        prev = state["sources"].get(src.id, {})
        last_attempt = prev.get("lastAttemptAt")
        due = (
            force
            or not prev.get("doc")
            or last_attempt is None
            or now - datetime.fromisoformat(last_attempt.replace("Z", "+00:00")) >= SCHEDULE_EVERY
        )
        entry = SourceEntry(
            id=src.id,
            url=prev.get("url") or by_id(src.page).url,
            kind=src.kind,
            ok=prev.get("ok", True),
            fetched_at=prev.get("fetchedAt"),
            last_success_at=prev.get("lastSuccessAt"),
            error=prev.get("error"),
        )
        warnings: list[str] = []
        usage: dict = {}
        src_state = dict(prev)
        doc = prev.get("doc")
        if due:
            src_state["lastAttemptAt"] = now_iso
            entry.fetched_at = now_iso
            src_state["fetchedAt"] = now_iso
            try:
                doc_new, updates, warnings, usage = _read(src, loader, ctx, prev)
                validate_doc(doc_new)
                expanded = src.expand(doc_new, ctx)
                check_sessions(expanded, *_range(doc_new))
                check_schedule_records(expanded)
                doc = doc_new
                src_state.update(updates)
                src_state.update(doc=doc, ok=True, error=None, lastSuccessAt=now_iso)
                entry.url = src_state["url"]
                entry.ok, entry.error, entry.last_success_at = True, None, now_iso
            except Exception as exc:  # noqa: BLE001 - keep last good data
                entry.ok = False
                entry.error = f"{type(exc).__name__}: {exc}"[:500]
                src_state.update(ok=False, error=entry.error)
        else:
            warnings.append("not due: reused last good document")

        result = ScheduleResult()
        if doc:
            try:
                result = src.expand(doc, ctx)
                check_schedule_records(result)
            except Exception as exc:  # noqa: BLE001 - one source never breaks the build
                # A kept document that no longer expands (a model or rules.yaml change since
                # it was read) publishes nothing for this source rather than stopping the feed.
                entry.ok = False
                entry.error = f"{type(exc).__name__}: {exc}"[:500]
                result = ScheduleResult()
        if not entry.ok:
            for s in result.sessions:
                s.stale = True
        result.warnings = warnings + result.warnings
        runs[src.id] = ScheduleRun(
            entry, result, result.warnings, usage or None, src_state.get("sha256")
        )
        if doc is not None or due:
            src_state["fingerprint"] = doc_fingerprint(doc)
            new_state[src.id] = src_state

    results = {k: r.result for k, r in runs.items()}
    notes = apply_overrides(results, sources) + drop_duplicates(results)
    for note in notes:
        for src in sources:
            if note.startswith(src.id):
                runs[src.id].warnings.append(note)
    return list(runs.values()), new_state


def _range(doc: dict) -> tuple[str | None, str | None]:
    return doc.get("validFrom"), doc.get("validTo")


def entry_dump(run: ScheduleRun) -> dict:
    out = run.entry.dump()
    out["validFrom"] = run.result.valid_from
    out["validTo"] = run.result.valid_to
    if run.sha256:
        out["sha256"] = run.sha256
    return out


def today_notices(runs: list[ScheduleRun], today: date) -> list[dict]:
    seen, out = set(), []
    for run in runs:
        for n in run.result.notices:
            d = n.dump()
            if d["to"] and d["to"] < today.isoformat():
                continue
            key = (d["facilityId"], d["text"])
            if key not in seen:
                seen.add(key)
                out.append(d)
    return out
