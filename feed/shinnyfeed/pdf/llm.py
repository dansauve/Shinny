"""Last-resort PDF extraction with the Claude API.

Runs only when all of these hold: the coordinate reader failed validation, the PDF hash
is new (results are cached by sha256 in state/llm_cache/), and ANTHROPIC_API_KEY is set.
The model comes from SHINNY_LLM_MODEL (default claude-opus-5-5). The output goes through
the same validation as every other method, and token usage is logged in the build log.
"""

from __future__ import annotations

import base64
import json
import os
from dataclasses import dataclass, field
from datetime import date, time
from pathlib import Path

from shinnyfeed.sessions import Slot

DEFAULT_MODEL = "claude-opus-5-5"
CACHE_DIR = Path(__file__).resolve().parents[2] / "state" / "llm_cache"

SCHEMA = {
    "type": "object",
    "properties": {
        "sessions": {
            "type": "array",
            "items": {
                "type": "object",
                "properties": {
                    "date": {
                        "type": "string",
                        "description": "YYYY-MM-DD, or empty for a template",
                    },
                    "weekday": {
                        "type": "integer",
                        "description": "0=Monday..6=Sunday; -1 when dated",
                    },
                    "start": {"type": "string", "description": "HH:MM, 24 h"},
                    "end": {"type": "string", "description": "HH:MM, 24 h"},
                    "rawLabel": {"type": "string", "description": "label exactly as printed"},
                },
                "required": ["date", "weekday", "start", "end", "rawLabel"],
                "additionalProperties": False,
            },
        }
    },
    "required": ["sessions"],
    "additionalProperties": False,
}

PROMPT = (
    "This PDF is a public ice rink schedule for {facility}. List every bookable session for "
    "the public (skating, hockey, stick and puck, ringette, figure skating, themed skates). "
    "Skip maintenance, closed and 'no activity' cells. If the PDF is a weekly template with "
    "no dates, give weekday and leave date empty; otherwise give the date (the schedule is "
    "around {today}) and weekday -1. Use the exact printed label for rawLabel, French and "
    "English parts included. Use a cell's own time note (e.g. 'until noon') over the row time."
)


@dataclass
class LlmResult:
    slots: list[Slot] = field(default_factory=list)
    template: list[tuple[int, time, time, str]] = field(default_factory=list)
    usage: dict = field(default_factory=dict)
    cached: bool = False


def enabled() -> bool:
    return bool(os.environ.get("ANTHROPIC_API_KEY"))


def _hm(text: str) -> time:
    h, m = text.strip().split(":")
    return time(int(h), int(m))


def _to_result(data: dict, usage: dict, cached: bool) -> LlmResult:
    out = LlmResult(usage=usage, cached=cached)
    for s in data["sessions"]:
        start, end = _hm(s["start"]), _hm(s["end"])
        if s.get("date"):
            out.slots.append(Slot(date.fromisoformat(s["date"]), start, end, s["rawLabel"]))
        elif 0 <= s.get("weekday", -1) <= 6:
            out.template.append((s["weekday"], start, end, s["rawLabel"]))
    return out


def extract(pdf: bytes, sha256: str, facility: str, today: date, client=None) -> LlmResult:
    """Ask Claude for the sessions in a PDF. Cached by hash; `client` is injectable for tests."""
    cache = CACHE_DIR / f"{sha256}.json"
    if cache.exists():
        stored = json.loads(cache.read_text(encoding="utf-8"))
        return _to_result(stored["data"], stored.get("usage", {}), cached=True)

    if client is None:
        import anthropic  # optional dependency: `uv sync --extra llm`

        client = anthropic.Anthropic()
    model = os.environ.get("SHINNY_LLM_MODEL") or DEFAULT_MODEL
    response = client.messages.create(
        model=model,
        max_tokens=16000,
        output_config={"format": {"type": "json_schema", "schema": SCHEMA}},
        messages=[
            {
                "role": "user",
                "content": [
                    {
                        "type": "document",
                        "source": {
                            "type": "base64",
                            "media_type": "application/pdf",
                            "data": base64.standard_b64encode(pdf).decode("ascii"),
                        },
                    },
                    {"type": "text", "text": PROMPT.format(facility=facility, today=today)},
                ],
            }
        ],
    )
    if response.stop_reason in ("refusal", "max_tokens"):
        raise RuntimeError(f"LLM extraction stopped: {response.stop_reason}")
    text = next(b.text for b in response.content if b.type == "text")
    data = json.loads(text)
    usage = {
        "model": model,
        "input_tokens": response.usage.input_tokens,
        "output_tokens": response.usage.output_tokens,
    }
    cache.parent.mkdir(parents=True, exist_ok=True)
    cache.write_text(json.dumps({"data": data, "usage": usage}, indent=2), encoding="utf-8")
    return _to_result(data, usage, cached=False)
