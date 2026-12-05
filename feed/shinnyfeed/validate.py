"""Checks before anything is published: per-source results and the whole feed."""

from __future__ import annotations

import json
from collections import Counter
from functools import cache
from pathlib import Path

import jsonschema

from shinnyfeed.models import SourceResult

SCHEMA_PATH = Path(__file__).resolve().parent.parent / "schema" / "feed.v1.schema.json"


class ValidationError(Exception):
    pass


@cache
def _schema() -> dict:
    schema = json.loads(SCHEMA_PATH.read_text(encoding="utf-8"))
    jsonschema.Draft202012Validator.check_schema(schema)
    return schema


@cache
def _validator() -> jsonschema.Draft202012Validator:
    return jsonschema.Draft202012Validator(_schema())


@cache
def _record_validator(kind: str) -> jsonschema.Draft202012Validator:
    """One record type (`status`, `session`, `notice`) checked against the schema's own `$defs`."""
    return jsonschema.Draft202012Validator({"$ref": f"#/$defs/{kind}", "$defs": _schema()["$defs"]})


def check_records(kind: str, records: list[dict]) -> None:
    """Each record against its schema definition, inside its source's run. A record the schema
    rejects then fails that one source, which keeps its last good data, instead of failing
    `check_feed` and with it every other source's update."""
    validator = _record_validator(kind)
    errors = []
    for i, rec in enumerate(records):
        for e in validator.iter_errors(rec):
            path = "/".join(str(p) for p in e.absolute_path)
            errors.append(f"{kind} {i}{'/' + path if path else ''}: {e.message}")
    if errors:
        raise ValidationError("schema: " + "; ".join(errors[:5]))


def check_schedule_records(result) -> None:
    """The sessions and notices a schedule source would publish."""
    check_records("session", [s.dump() for s in result.sessions])
    check_records("notice", [n.dump() for n in result.notices])


def check_status_result(result: SourceResult, expected_ids: set[str]) -> None:
    """Every catalogued facility for the source gets exactly one status, and nothing else."""
    if not result.status:
        raise ValidationError("no status rows parsed")
    counts = Counter(s.facility_id for s in result.status)
    dupes = sorted(i for i, n in counts.items() if n > 1)
    missing = sorted(expected_ids - counts.keys())
    extra = sorted(counts.keys() - expected_ids)
    problems = []
    if dupes:
        problems.append(f"duplicate status for {dupes}")
    if missing:
        problems.append(f"missing status for {missing}")
    if extra:
        problems.append(f"status for facilities outside this source: {extra}")
    if problems:
        raise ValidationError("; ".join(problems))


def schema_errors(feed: dict) -> list[str]:
    return [
        f"{'/'.join(str(p) for p in e.absolute_path) or '<root>'}: {e.message}"
        for e in _validator().iter_errors(feed)
    ]


def reference_errors(feed: dict) -> list[str]:
    facility_ids = {f["id"] for f in feed["facilities"]}
    source_ids = {s["id"] for s in feed["sources"]}
    errors = []
    for kind in ("status", "sessions", "notices"):
        for i, rec in enumerate(feed[kind]):
            if rec["facilityId"] not in facility_ids:
                errors.append(f"{kind}/{i}: unknown facilityId {rec['facilityId']!r}")
            if "sourceId" in rec and rec["sourceId"] not in source_ids:
                errors.append(f"{kind}/{i}: unknown sourceId {rec['sourceId']!r}")
    for fav in feed["family"]["favourites"]:
        if fav not in facility_ids:
            errors.append(f"family: unknown favourite {fav!r}")
    if len(facility_ids) != len(feed["facilities"]):
        errors.append("duplicate facility ids")
    return errors


def check_feed(feed: dict) -> None:
    errors = schema_errors(feed) + reference_errors(feed)
    if errors:
        raise ValidationError("feed invalid:\n  " + "\n  ".join(errors[:20]))


def check_sessions(result, valid_from: str | None = None, valid_to: str | None = None) -> None:
    """Sanity rules for any schedule method (html, pdf, llm, rule)."""
    from collections import Counter
    from datetime import date, datetime, timedelta

    from shinnyfeed.sessions import MAX_PER_DAY

    problems = []
    per_day: Counter = Counter()
    seen = set()
    lo = date.fromisoformat(valid_from) if valid_from else None
    hi = date.fromisoformat(valid_to) if valid_to else None
    for s in result.sessions:
        start, end = datetime.fromisoformat(s.start), datetime.fromisoformat(s.end)
        dur = end - start
        if not timedelta(minutes=15) <= dur <= timedelta(hours=13):
            problems.append(f"{s.facility_id} {s.start}: duration {dur}")
        if start.hour < 6:
            problems.append(f"{s.facility_id} {s.start}: starts before 6:00")
        if end.date() != start.date():
            problems.append(f"{s.facility_id} {s.start}: ends after midnight")
        if (lo and start.date() < lo) or (hi and start.date() > hi):
            problems.append(f"{s.facility_id} {s.start}: outside {valid_from}..{valid_to}")
        key = (s.facility_id, s.start, s.activity, s.title)
        if key in seen:
            problems.append(f"{s.facility_id} {s.start}: duplicate {s.title}")
        seen.add(key)
        per_day[(s.facility_id, start.date())] += 1
    for (fid, day), n in per_day.items():
        if n > MAX_PER_DAY:
            problems.append(f"{fid} {day}: {n} sessions in one day")
    if problems:
        raise ValidationError("; ".join(problems[:10]))
