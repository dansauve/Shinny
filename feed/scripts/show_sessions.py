"""Print a built feed as a readable table: sessions per facility per day, plus statuses.

Usage: uv run python scripts/show_sessions.py public/v1/feed.json [--facility ID] [--days N]
"""

from __future__ import annotations

import argparse
import json
from collections import defaultdict
from datetime import datetime
from pathlib import Path

ICON = {
    "public_skate": "SK",
    "family_hockey": "FH",
    "shinny": "SH",
    "stick_puck": "SP",
    "other": "--",
}


def main() -> None:
    p = argparse.ArgumentParser()
    p.add_argument("feed", type=Path)
    p.add_argument("--facility", action="append")
    p.add_argument("--days", type=int, default=15)
    p.add_argument("--summary", action="store_true", help="counts only")
    args = p.parse_args()
    feed = json.loads(args.feed.read_text(encoding="utf-8"))
    names = {f["id"]: f["name"] for f in feed["facilities"]}

    by_fac: dict[str, dict[str, list]] = defaultdict(lambda: defaultdict(list))
    for s in feed["sessions"]:
        if args.facility and s["facilityId"] not in args.facility:
            continue
        by_fac[s["facilityId"]][s["start"][:10]].append(s)

    print(f"generated {feed['generatedAt']}")
    for fid, days in sorted(by_fac.items()):
        total = sum(len(v) for v in days.values())
        sources = sorted({s["sourceId"] for v in days.values() for s in v})
        print(f"\n## {names.get(fid, fid)} ({total} sessions; {', '.join(sources)})")
        if args.summary:
            continue
        for day in sorted(days)[: args.days]:
            d = datetime.fromisoformat(day)
            items = sorted(days[day], key=lambda s: s["start"])
            cells = [
                f"{s['start'][11:16]}-{s['end'][11:16]} {ICON[s['activity']]} {s['title']}"
                + (" *" if s.get("registration") else "")
                + (" (stale)" if s.get("stale") else "")
                for s in items
            ]
            print(f"  {d:%a %b %d}: " + " | ".join(cells))

    print("\n## Notices")
    for n in feed["notices"]:
        print(f"  {n['facilityId']}: {n['text']} ({n['from']} to {n['to']})")
    print("\n## Sources")
    for s in feed["sources"]:
        print(f"  {'ok   ' if s['ok'] else 'STALE'} {s['id']:<30} {s.get('error') or ''}")


if __name__ == "__main__":
    main()
