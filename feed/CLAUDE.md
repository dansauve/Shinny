# CLAUDE.md: feed/ (Shinny scraper)

This folder turns city web pages and PDFs into one `feed.json` that the Shinny app reads. Read `../docs/PLAN.md` (sections 3 to 5) and `../docs/SOURCES.md` (real selectors and golden data) before touching a parser.

## Stack
- Python 3.12, managed with `uv` (project root is this folder).
- `httpx` (fetch), `selectolax` (HTML), `pdfplumber` (PDF words with x/y positions), `pydantic` (models), `jsonschema` (contract check), `anthropic` (PDF fallback only, optional), `pytest`, `ruff`.
- GitHub Actions (`../.github/workflows/feed.yml`) runs the build on a cron and deploys `public/` to GitHub Pages.

## Layout (paths relative to `feed/`)
```
shinnyfeed/
  sources/          one module per source: fetch(client) -> RawPage, parse(raw, today) -> SourceResult
  pdf/              grid readers (weekly template, colour-coded template, month calendar, weekly list), LLM fallback
  taxonomy.py       label -> activity (+ also activities), ages, registration flag
  build.py          run sources, merge, holiday overrides, keep last good, write feed.json
  schedule_run.py   schedule cadence, PDF hash reuse, LLM fallback, stale handling
config/
  facilities.yaml   ids, names, kind, lat/lng, links (hand-maintained)
  rules.yaml        recurring slots (DDO arenas, Kirkland arena, Dorval outdoor hours)
  taxonomy.yaml     EN + FR label patterns
  family.yaml       family favourites (facility ids)
schema/feed.v1.schema.json
fixtures/<date>/    raw HTML/JSON/PDF snapshots used by tests
state/last_good.json  last successful output per source (committed by the Action)
scripts/snapshot.py
tests/
public/v1/feed.json   build output (not committed; deployed to Pages)
```

## Commands
- `uv run python -m shinnyfeed.build --out public/v1/feed.json` builds the feed (network).
- `uv run python -m shinnyfeed.build --offline fixtures/2026-12-01 fixtures/2026-12-02 fixtures/2026-12-03 fixtures/2026-12-04 --today 2026-12-01` builds from fixtures (no network, frozen date). Later folders replace earlier pages; `2026-12-02` only adds Kirkland's outdoor JSON, `2026-12-03` Kirkland's outdoor rinks page and the Holleuffer PDF (plus the Sainte-Anne-de-Bellevue and Baie-D'Urfé pages, snapshot only), `2026-12-04` DDO's arenas page.
- `uv run pytest` runs all tests. `uv run ruff check . && uv run ruff format .` before committing.
- `uv run python scripts/snapshot.py` saves fresh fixtures (network).
- `uv run python scripts/show_sessions.py public/v1/feed.json` prints a built feed as a per-day table.
- `--force-schedules` on the build reads schedule pages and PDFs now instead of waiting for the twice-a-day cadence (offline builds always do).

## Rules
- **Tests never touch the network.** Parse saved fixtures only. When a site changes, add a new fixture folder and keep the old one.
- **Golden tests first.** `../docs/SOURCES.md` has a real Beaconsfield arena week (Nov 30 to Dec 6, 2026) and the Dorval status table from Dec 1. Encode those as expected outputs before writing the parsers.
- **Status from CSS classes, not words** (Dorval `c-state--open|closed`, DDO row class `etat-*`). Dorval prints "Fermée" on its English page.
- **Never hardcode PDF URLs.** Discover them from the parent page every run by link text. The one exception is `PdfLink.last_known` for a parent page scripts can't always load (Kirkland's Cloudflare challenge): used only when the page fails, logged every time (SOURCES.md section 14). Don't add one for a page that loads.
- **PDFs: use word coordinates, never flattened text.** Flattened text loses grid columns (see Dorval in SOURCES.md). Render page 1 to PNG when designing a reader and look at it.
- **Never publish half-parsed data.** If a source fails validation, keep its last good data, set `ok: false` on the source and `stale: true` on its records.
- **The schema is a contract with the app.** Breaking changes bump `version` and publish under `/v2/` while `/v1/` keeps working. Keep `../docs/feed.sample.json` valid against the schema (a test checks it).
- **Be polite to city sites.** User-Agent `ShinnyFeed/1.0 (+https://github.com/dansauve/Shinny)`, one request per source per run, honor ETag / Last-Modified, respect robots.txt, back off on errors. Status every 30 min at :17 and :47 (6:00 to 23:00 America/Toronto), schedules twice a day.
- **LLM fallback is last resort and optional.** Only for PDFs, only when the PDF hash changed and the coordinate reader failed validation, only if `ANTHROPIC_API_KEY` is set. Model from `SHINNY_LLM_MODEL`. Cache by hash. Log token usage. Never commit keys.
- **Times** are `America/Toronto` with offsets in the output. Test across the DST change.
- Unknown activity labels go to the run log and map to `other`; never drop them silently.
- Keep source labels in `rawLabel` (French included); `title` is a clean English display name.
- Minimize em dashes in docs and user-facing strings.

## Done means
Tests pass, the built `feed.json` validates against the schema, `../docs/SOURCES.md` is updated for any source you touched, and the commit message lists which sources changed and how you verified them.
