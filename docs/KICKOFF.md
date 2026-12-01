# Shinny kickoff

## Repo setup (5 minutes, you)

1. Repo: `dansauve/Shinny` (done). Public is recommended (free Actions minutes and Pages; nothing secret lives in it).
2. Clone it next to your other apps, e.g. `~/Cowork/Shinny`.
3. Unzip the starter kit into the repo root so you have `CLAUDE.md`, `docs/`, `feed/CLAUDE.md`, `app/CLAUDE.md`. Commit: "Add Shinny plan and sources".
4. GitHub repo Settings › Pages › Source: **GitHub Actions**.
5. Optional: Settings › Secrets › Actions › `ANTHROPIC_API_KEY` (only used for PDF fallback).
6. Run `claude` from the repo root.

You can run the two prompts below in **two terminals at the same time**. They only meet at `docs/feed.sample.json`.

---

## Prompt 1: the feed (milestones M0 to M2)

```
You're building the feed half of Shinny. Read CLAUDE.md, feed/CLAUDE.md, docs/PLAN.md (sections 3, 4, 5, 7) and docs/SOURCES.md before doing anything.

Work through milestones M0, M1 and M2 in order. Use plan mode at the start of each milestone and show me the plan. Commit at the end of each milestone with all tests passing.

M0 (spike):
- Scaffold feed/ with uv (Python 3.12), ruff and pytest, plus .github/workflows/snapshot.yml (manual trigger) and feed.yml (cron, not enabled yet).
- Write feed/scripts/snapshot.py that fetches every source in docs/SOURCES.md, discovers PDF links from parent pages by link text, and saves everything to feed/fixtures/<today>/ with a manifest.json (url, status, sha256, content-type).
- Run it here. Then resolve every "Confirm" item in docs/SOURCES.md by inspecting the saved files: Kirkland arena format, Pointe-Claire's current outdoor status page, DDO state class names, DDO Wednesday/Saturday/Sunday public skating times, and the Dorval PDF grid (render page 1 of each PDF to PNG and look at it).
- Update docs/SOURCES.md with what you found. Tell me if any source looks like it will block GitHub's runners and give me the command to trigger snapshot.yml so we can check.

M1 (live status):
- feed/schema/feed.v1.schema.json matching docs/PLAN.md section 4. Add a test that docs/feed.sample.json validates.
- config/facilities.yaml for every facility in SOURCES.md (look up addresses; set lat/lng to the best of your ability and mark any you're unsure of).
- Status parsers: Dorval, DDO outdoor, Pointe-Claire outdoor, Montreal open data (Pierrefonds-Roxboro, L'Île-Bizard). Golden test: the Dorval statuses listed in SOURCES.md.
- build.py with per-source ok/stale handling and state/last_good.json. A test proves a broken source keeps its last good data.
- Enable feed.yml: every 20 minutes 6:00 to 23:00 America/Toronto, deploy feed/public to GitHub Pages, commit state/last_good.json.

M2 (schedules):
- Taxonomy (config/taxonomy.yaml) covering every label in SOURCES.md, EN and FR. Unknown labels log and map to "other".
- Beaconsfield weekly HTML table. Golden test: the Nov 30 to Dec 6 arena table in SOURCES.md, exactly.
- Rules: DDO arenas and Dorval outdoor hours from config/rules.yaml, with a page-hash watcher.
- PDF readers using pdfplumber word coordinates: weekly template grid (Dorval season + holiday), month calendar (Bob-Birnie), weekly list with a separate time column (Beaconsfield next week). Validate everything. LLM fallback only if ANTHROPIC_API_KEY is set.
- Holiday overrides (Dorval Dec 21 to Jan 3) and Bob-Birnie holiday notices.
- For each PDF source, write a golden JSON from the real fixture and show me a table of what you extracted so I can check it against the PDF once.

Don't build anything in app/. Stop after M2 and give me: the Pages URL, a summary of today's feed (sessions per facility, statuses), and any source that's flaky.
```

---

## Prompt 2: the iOS app (milestones M3 to M6)

```
You're building the iOS half of Shinny. Read CLAUDE.md, app/CLAUDE.md and docs/PLAN.md (sections 4, 6, 7), and open the mockup link in app/CLAUDE.md to match the screens.

Horizon is my shared design system package. Ask me for its path before you start, then use its colors, type and components. If Shinny needs a component that Float, Rays or Daybreak could reuse (filter chip row, status pill, day strip), add it to Horizon instead of keeping it in this app.

Work through M3 to M6 in order, using plan mode at the start of each and committing at the end with tests passing.

M3 (app shell):
- Create app/Shinny.xcodeproj (iOS 17+, Swift 6) and a local package app/ShinnyKit for pure logic.
- ShinnyKit: Codable models for feed v1 (unknown enum values decode to .unknown/.other), FeedClient (ETag, disk cache), FeedStore (@Observable, injected clock) with now / later-today / filters / favourites merge. Unit tests decode docs/feed.sample.json and test now/next with a frozen clock.
- Screens: Now, Schedule, Rink detail, Rinks (with personal stars in NSUbiquitousKeyValueStore plus family favourites from the feed). Freshness labels, PDF badges, "No live status, check in person".
- Feed URL in Config.xcconfig (SHINNY_FEED_URL). Until the real feed is live, point it at docs/feed.sample.json bundled in the app.

M4 (reminders, calendar, share): one-off and weekly reminder rules, lead times, rebuild after each refresh, 64-notification cap, "tell me if it's cancelled", EventKit write-only add, ShareLink text. Unit-test rule expansion including the DST change.

M5 (map): MapKit with arena pills and outdoor status dots, layer filter (All, Open now, Arenas, Outdoor), Home coordinate in Settings, "Closest to home" sheet.

M6 (family release): app icon in the Horizon family style (circle and waterline, ice under the line), BGAppRefreshTask, TestFlight-ready settings. Give me a checklist for creating the "Family" TestFlight group.

After each milestone, run the app in the iPhone 16 simulator, take screenshots of the screens you touched, and compare them with the mockup.
```

---

## Handy follow-ups

- "Run the feed build offline against the latest fixtures and show me what Saturday looks like for Dorval and Beaconsfield."
- "A city changed its page. Snapshot it, diff against the last fixture, fix the parser, add the new fixture to the tests."
- "Add <city> as a source following the same pattern as Beaconsfield."
