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
def _validator() -> jsonschema.Draft202012Validator:
    schema = json.loads(SCHEMA_PATH.read_text(encoding="utf-8"))
    jsonschema.Draft202012Validator.check_schema(schema)
    return jsonschema.Draft202012Validator(schema)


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
