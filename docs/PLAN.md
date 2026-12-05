# Shinny: build plan

A family-only iOS app that shows, in one place, whether the West Island's arenas and outdoor rinks are open right now and when the next public skate, family hockey, shinny, stick & puck or ringette session is. Not for sale. Distributed to family phones through TestFlight.

Name: **Shinny**. Repo: `dansauve/Shinny`.
Mockup: https://claude.ai/artifact/ND7t1TKgt818NFdpgZk5p8

---

## 1. Decisions already made

| Topic | Decision |
|---|---|
| Architecture | A small scheduled **feed** job scrapes every source and publishes one `feed.json`. The app only reads that file. Parsers get fixed in `feed/`, never by reinstalling the app. |
| Look | Horizon family look (shared package with Float, Rays, Daybreak). Gold means "now". |
| v1 scope | Now, Schedule, Rink detail, Rinks list with favourites, Map, session reminders (one-off and weekly), Add to Calendar, Share, family distribution with shared family favourites. |
| Out of v1 | Widgets, push alerts when a rink opens, Watch, French UI. Listed under "Later". |

---

## 2. Architecture

One repo, `dansauve/Shinny`, with two parts that only talk through `feed.json`:

```
 city websites (HTML + PDF)               GitHub repo: dansauve/Shinny
 ┌──────────────────────┐  every 30 min   ┌──────────────────────────────────┐
 │ Dorval, DDO, PC, ... │ ◄────────────── │ .github/workflows/feed.yml       │
 └──────────────────────┘  (status)       │   uv run python -m shinnyfeed... │
                           2x a day       │   fetch → parse → validate       │
                           (schedules)    │   → deploy feed/public to Pages  │
                                          └───────────────┬──────────────────┘
                                                          │ https://dansauve.github.io/Shinny/v1/feed.json
                                                          ▼
                                          ┌──────────────────────────────────┐
                                          │ app/  Shinny iOS (SwiftUI)       │
                                          │ cache, now/next, reminders,      │
                                          │ calendar, map, share             │
                                          └──────────────────────────────────┘
```

```
Shinny/
  CLAUDE.md               project overview (short)
  docs/                   PLAN.md, SOURCES.md, feed.sample.json
  feed/                   Python scraper + feed/CLAUDE.md
  app/                    Xcode project + app/CLAUDE.md
  .github/workflows/      feed.yml (cron + Pages), snapshot.yml (manual)
```

**Public or private repo**
- **Public (recommended):** free unlimited Actions minutes and free GitHub Pages. Nothing in the repo is secret: public municipal data plus the family favourites list (rink IDs). The Claude API key lives in Actions secrets.
- **Private:** works if your GitHub plan includes Pages for private repos (Pro). Free private minutes (2,000/month) cover a 30-minute cron limited to 6:00 to 23:00.

The contract is `feed/schema/feed.v1.schema.json`. `docs/feed.sample.json` must always validate against it, and the app decodes it in a unit test.

**Refresh cadence**
- Status pages: every 30 minutes (at :17 and :47), 6:00 to 23:00 Montreal time, started by cron-job.org with GitHub's cron as a backup. City staff update these a few times a day, so this is effectively live.
- Schedule pages and PDFs: twice a day. A PDF is only re-parsed when its SHA-256 changes.
- The app refreshes on launch, on pull-to-refresh, when returning to the foreground after 10 minutes, and in a `BGAppRefreshTask`. It sends `If-None-Match` so unchanged feeds cost nothing.

---

## 3. Sources (as of Dec 1, 2026)

Summary below. **Real selectors, markup samples and golden data are in `docs/SOURCES.md`.** Kirkland's pages sit behind Cloudflare, which challenged a cloud container on Dec 1 but let GitHub's runner through on Dec 3; its arena schedule lives in `config/rules.yaml`, checked against the page whenever it answers. Kirkland's outdoor rink status JSON on the same host has answered every time (added Dec 2).

| City | Facility | URL | Format found | We extract | Parser |
|---|---|---|---|---|---|
| Dorval | Refrigerated Covered Rink + 5 outdoor rinks + trails | `ville.dorval.qc.ca/en/leisure-and-culture/sport-and-leisure-activities/winter-facilities-conditions` | HTML. One heading per facility with a plain status word ("Open", "Closed", sometimes French "Fermée" on the English page). No timestamp. | Status | HTML selectors |
| Dorval | Covered rink schedule | PDF links on the same page: 2026–27 season schedule and holiday schedule (Dec 21 to Jan 3). Rules PDFs for family hockey, shinny, stick & puck, ringette, skating. | PDF | Sessions + holiday override | PDF pipeline (section 5) |
| Dorval | Outdoor rink hours | Text on the same page: Mon to Fri 5 to 9 PM, Sat and Sun 9 AM to 9 PM | Static | Opening hours rule | `config/rules.yaml` |
| Beaconsfield | Arena (also pool, gym: ignore) | `beaconsfield.ca/en/culture-and-leisure/leisure-and-community-life/public-activities-schedule` | **HTML table per facility for the current week** ("Arena schedule", e.g. Nov 30 to Dec 6) + PDFs for this week and next (file names like `43- 30NO-6DE.pdf`). Labels: `PUBLIC SKATE`, `FIGURE SKATE`, `* ADULT SHINNY HOCKEY (15+)`, `* SHINNY HOCKEY 35+`, `* MINI SHINNY / RINGUETTE (4-7)`, `***** JUNIOR SHINNY HOCKEY (8-14)`, `NO PUBLIC ACTIVITY`. | Sessions (this week from HTML, next week from PDF) | HTML table + PDF pipeline |
| Beaconsfield | 6 outdoor rinks (Beacon Hill, Beaconsfield Heights, Briarwood, Christmas, Drummond, Windermere) | `beaconsfield.ca/en/outdoor-rinks-and-ski-trails` names none; the parks page and the city map's `/api/v1/pois` list them | No per-rink status published | Facilities only (on the map). App shows "No live status, check in person" | `config/facilities.yaml` by hand |
| Kirkland | Arena | `ville.kirkland.qc.ca/culture-and-recreation/open-activities/skating-and-hockey-arena` | Plain text: Fall/Winter sessions by weekday with dated exceptions, plus school-holiday specials. Behind Cloudflare, which sometimes challenges scripts. | Sessions | `config/rules.yaml` recurring rules, checked against a browser-saved copy |
| Kirkland | Outdoor rinks in 5 parks (Holleuffer refrigerated) | `ville.kirkland.qc.ca/rinks-page/api/v1/rinks/` (JSON behind the status widget on `.../winter-activities/outdoor-skating-rinks`) | JSON: per park, open/closed for a rink with boards and a small rink, ice quality, one `lastUpdated` | Status + quality + city timestamp; Holleuffer sessions from its weekly PDF (colour-coded, published while open) | JSON (`sources/kirkland.py`); PDF (`pdf/color_grid.py`) |
| Pointe-Claire | Bob-Birnie Arena | `pointe-claire.ca/en/culture-sports-and-recreation/sports-and-leisure/bob-birnie-arena-services-and-activities` | Monthly **PDF** "Public Skating Schedule – <Month> 2026" (`/assets/images/Documents/1126_Horaire_EN.pdf`): text-based calendar grid, Sunday to Saturday, entries like `1PM – 2:20PM`, `NO SKATING`. Family Hockey, Hockey 12+ and Stick and Puck run only on special (holiday) schedules; page currently says none are offered until the Holiday Break. | Sessions + notices | PDF pipeline; page text for notices |
| Pointe-Claire | Outdoor rinks | `pointe-claire.ca/en/culture-sports-and-recreation/parks-and-outdoor-facilities/outdoor-rinks` (old `external-rinks` URL is 404) | No status table yet on Dec 1 (pre-season). 2023-24 format was a table: Location, Facility, Status, plus "Last modification: <date> – <time>" | Status + city timestamp | HTML selectors, `unknown` until published |
| DDO | Civic Centre arenas (3 rinks) | `ville.ddo.qc.ca/en/play/sports-and-leisure/arenas-and-skating-rinks/` | Text bullets: Public skating Wed, Sat, Sun (Sep 9, 2026 to May 15, 2027); Adult public skating Tue and Thu 10 to 11 AM (Sep 8 to May 13). Exact Wed/Sat/Sun times to confirm. | Sessions | `config/rules.yaml` recurring rules, checked weekly for text changes |
| DDO | Outdoor rinks in about 14 parks | `parcs.ddo.qc.ca/en/EtatInstallations/Sports/winter` (Soluqual platform) | `table.etat-table` per activity group. Status is the row class (`etat-Close`, expect `etat-Good` / `etat-Passable`); inspection time in the row `th[title]`. | Status + quality + city timestamp | HTML selectors |
| Sainte-Anne-de-Bellevue | Outdoor rinks at Aumais (all-season) and Harpell (2 in winter). No arena. | `ville.sainte-anne-de-bellevue.qc.ca/citoyens/loisirs-et-culture/installations-recreatives/parcs-municipaux` | Parks page text. No status, hours or schedule published | Facilities only (on the map). App shows "No live status, check in person" | `config/facilities.yaml` by hand |
| Baie-D'Urfé | Outdoor rinks at Balsam, Picardy and Red Barn. No arena. | `baie-durfe.qc.ca/en/the-town/page/baie-durfe-skating-rinks` | HTML table: daily 8 a.m. to 10 p.m., mid-December to March, weather permitting. No status | Facilities only (on the map). App shows "No live status, check in person" | `config/facilities.yaml` by hand |
| Bonus | Pierrefonds-Roxboro, L'Île-Bizard outdoor rinks | montreal.ca park pages (`montreal.ca/lieux/<park>`). The open data XML feed was retired, and the city-wide list's borough filter is disallowed by robots.txt | HTML condition cards: rink type, "Mis à jour le" stamp, status badge | Status + city timestamp | HTML selectors, one page per park |
| Bonus | Sportplexe Pierrefonds | `montreal.ca/articles/patinage-libre-interieur-et-exterieur-pierrefonds-roxboro-11257` | HTML tables (Activité, Dates, Horaire) | Sessions | HTML table |

**Rule:** never hardcode a PDF URL. Always discover PDF links from the parent page on each run (match by link text such as "schedule" / "horaire" and by date ranges in the text), because file names change weekly or monthly. Exception: Kirkland's outdoor rinks page is behind a Cloudflare challenge that sometimes blocks scripts, so its Holleuffer schedule link keeps a `last_known` URL that is read only when the page fails, with a warning (SOURCES.md section 14).

---

## 4. Feed contract (`feed.json`, v1)

Full sample: `feed.sample.json`. Shape:

```jsonc
{
  "version": 1,
  "generatedAt": "2026-12-12T14:40:00Z",
  "timezone": "America/Toronto",
  "sources": [
    { "id": "dorval-conditions", "url": "...", "kind": "html-status",
      "ok": true, "fetchedAt": "...", "lastSuccessAt": "...", "error": null }
  ],
  "facilities": [
    { "id": "dorval-covered-rink", "name": "Dorval Covered Rink", "city": "dorval",
      "kind": "covered",            // arena | covered | outdoor
      "lat": 45.0, "lng": -73.0,    // set by hand in config/facilities.yaml
      "address": "...", "links": { "cityPage": "...", "rules": ["..."] } }
  ],
  "status": [
    { "facilityId": "dorval-covered-rink", "state": "open",  // open | closed | good | fair | poor | unknown
      "rawLabel": "Open", "cityUpdatedAt": null, "observedAt": "...",
      "sourceId": "dorval-conditions", "stale": false }
  ],
  "sessions": [
    { "id": "sha1(facility+start+activity+title)", "facilityId": "beaconsfield-arena",
      "activity": "shinny",          // public_skate | family_hockey | shinny | stick_puck | ringette | other
      "alsoActivities": ["ringette"],  // optional: other activities it counts as (mixed sessions)
      "title": "Mini Shinny / Ringette (4–7)", "rawLabel": "* MINI SHINNY / RINGUETTE (4-7)",
      "ageMin": 4, "ageMax": 7,
      "start": "2026-12-11T17:00:00-05:00", "end": "2026-12-11T17:50:00-05:00",
      "sourceId": "beaconsfield-weekly-html", "method": "html" }  // html | pdf | llm | rule | manual
  ],
  "notices": [
    { "facilityId": "dorval-covered-rink", "text": "Holiday schedule Dec 21 to Jan 3",
      "from": "2026-12-21", "to": "2027-01-03", "url": "..." }
  ],
  "family": { "favourites": ["dorval-covered-rink", "beaconsfield-arena", "kirkland-arena"] }
}
```

Rules
- Sessions cover today plus the next 14 days. Past sessions are dropped.
- A failing source never breaks the feed: its entry gets `ok: false`, and its last good `status` / `sessions` are kept with `stale: true`.
- Breaking changes bump `version` and publish to `/v2/` alongside `/v1/` until the app is updated.
- `family.favourites` comes from `config/family.yaml`. Editing that file (by hand or by asking Claude Code) updates every family phone.

### Activity taxonomy (`config/taxonomy.yaml`)

| activity | Matches (case-insensitive, EN + FR) |
|---|---|
| `public_skate` | public skate, public skating, patinage libre, adult skating (tag `adult`), recreational skating |
| `family_hockey` | family hockey, hockey familial, hockey libre famille |
| `shinny` | shinny, hockey libre, hockey 12+, mini shinny, junior shinny, shinny 35+ |
| `stick_puck` | stick and puck, stick & puck, bâton-rondelle, stick and puck/ring (titled "Stick & Puck / Ring", also ringette) |
| `ringette` | ringette, ringuette |
| `other` | figure skate, preschool skating, anything unmatched (logged) |

A session can count as more than one activity: `also` in `taxonomy.yaml` adds `alsoActivities` to every session whose label mentions ringette (or Dorval's "puck / ring"), so "Mini shinny / ringuette" is `shinny` with `alsoActivities: ["ringette"]`. The app lists it under both filters. A change to `taxonomy.yaml` makes the next schedule read re-parse every PDF once, since some cached parses hold classified sessions.

Ages are parsed from the label: `(8-14)` → 8..14, `(15+)` / `35+` → min only. Leading asterisks are stripped. Unmatched labels are written to the run log so new activity names get noticed.

---

## 5. Parsing strategy

**HTML (status and Beaconsfield tables).** `httpx` + `selectolax` (or BeautifulSoup). One module per source in `feed/sources/`, each exposing `fetch() -> RawPage` and `parse(raw) -> SourceResult`. Selectors are tested against saved fixtures.

**Rule-based (DDO arenas, Dorval outdoor hours).** `config/rules.yaml` holds recurring weekly slots with date ranges. A watcher hashes the relevant paragraph on the city page and logs a warning when it changes, so rules don't silently drift.

**PDFs (Dorval covered rink, Bob-Birnie monthly, Beaconsfield next week).** Two tiers, cheapest first:
1. **Text + layout extraction** with `pdfplumber` (words with x/y positions). For calendar grids, map words to weekday columns by header x-ranges and to date cells by y-ranges, then regex the times (`1PM – 2:20PM`, `13:00 - 14:20`, `13 h à 14 h 20`).
2. **LLM extraction fallback** with the Claude API when tier 1 fails validation or a layout is new. Send the PDF, require a strict JSON tool schema (list of `{date, start, end, rawLabel}`), then run the same validation. Only runs when the PDF hash changes, so cost stays at a few cents a month. Model name comes from an env var.

**Validation (all methods).** End after start; times between 6:00 and 23:59; dates inside the document's stated range; no more than N sessions per facility per day; every `rawLabel` maps to the taxonomy or is logged. If validation fails, keep last good data and mark the source stale. Never publish half-parsed output.

**Holiday overrides.** Each schedule source carries `validFrom` / `validTo`. When a holiday schedule overlaps a regular one for the same facility, the holiday schedule wins for those dates.

**Etiquette.** Descriptive `User-Agent` (`ShinnyFeed/1.0 (+https://github.com/dansauve/Shinny)`), one request per source per run, respect `robots.txt`, honor `ETag` / `Last-Modified`, and back off on errors.

---

## 6. iOS app

**Stack.** Swift 6, SwiftUI, iOS 26+ (Horizon's floor), `@Observable`. Dependencies: Horizon only. No SwiftData needed: the feed is cached as a JSON file in Application Support.

**Modules**

| Module | Responsibility |
|---|---|
| `FeedClient` | Fetch with `ETag`, decode `Codable` models, write cache, expose `lastUpdated`. |
| `FeedStore` (`@Observable`) | Current feed, favourites merged with family favourites, derived "now" and "later today" lists, filters. Inject a `Clock` so tests can freeze time. |
| `Favourites` | Personal stars in `NSUbiquitousKeyValueStore` (syncs across one person's devices). Family favourites come from the feed and can't be unstarred, only hidden. |
| `ReminderService` | `UNUserNotificationCenter`. Two kinds: one-off (a session ID) and weekly rule (`facilityId + activity + weekday + start time`). After every feed refresh, rebuild pending notifications from rules for the next 14 days. Stay under iOS's 64 pending-notification limit (nearest first). If a reminded session vanished from the feed and "Tell me if it's cancelled" is on, post a "Cancelled" notification. Not while the rink's live status is stale: sessions published only while a rink is open drop out when its page can't be read, so the app waits for a fresh status before calling them cancelled. |
| `CalendarService` | EventKit write-only access (`requestWriteOnlyAccessToEvents`), add one event with location and source URL in notes. |
| `ShareService` | `ShareLink` text: "Family Hockey at Kirkland Arena, Sat 10:30. Who's in?" |
| `MapScreen` | MapKit `Map` with `Annotation`s: arena pills, outdoor dots coloured by status, layer filter (All, Open now, Arenas, Outdoor). "Closest to home" uses a Home coordinate set once in Settings (avoids an ongoing location permission), sorted by driving distance from Apple Maps (MapKit ETA for a 3 a.m. departure, so live traffic does not reorder it; kept on the phone per Home; a straight line until measured). |
| `BackgroundRefresh` | `BGAppRefreshTask` to refresh the feed and rebuild reminders. Best effort: iOS decides when it runs. |

**Screens** (see mockup)
1. **Now**: activity filter chips (All, or one activity at a time); hero card (gold "NOW" pill and progress bar for a session in progress, otherwise "IN 50 MIN"); "Later today" list with bell buttons; Favourites strip.
2. **Schedule**: 7-day strip, activity chips as on Now (All, or one activity at a time), the whole day as one list in time order, `PDF` badge on sessions read from a PDF, holiday notice banner.
3. **Rink detail**: status pill with "checked N min ago on <city site>", Directions / Rules / City page, Today and This week, "where this schedule comes from" card linking the original PDF.
4. **Reminder sheet**: lead time (At start, 15 min, 30 min, 1 hour), "Every <weekday>" toggle, "Tell me if it's cancelled" toggle, Add to Calendar, Ask the family (share).
5. **Map**: as above, with a "Closest to home" sheet.
6. **Rinks**: search, Arenas / Outdoor segments, grouped by city, status chip + data source line, star toggles, Family favourites card.

**Trust and freshness.** Every status shows its age. Over 24 hours old, the pill turns grey and reads "Not updated since <day>". Facilities with no published status say "No live status, check in person" rather than guessing.

**Horizon.** Use Horizon colours, type and components. Activity colours: public skate = sky, family hockey = coral, shinny = sea, stick & puck = seafoam, ringette = violet (Shinny's own token; a mixed session's bar shows both colours); status open = green, fair = gold-dark, closed = grey. Colour is never the only signal (labels and dots always accompany it). If a component is useful to other apps (filter chip row, status pill, day strip), add it to Horizon right away instead of keeping it app-local.

**Distribution.** TestFlight external group "Family" (first build needs a short Beta App Review). Builds expire after 90 days, so plan one rebuild mid-season. Never submit for App Store release.

---

## 7. Milestones

Each milestone is one branch and one PR. Claude Code runs the tests before calling a milestone done.

### M0. Spike (half a day)
- Scaffold `feed/` (uv, pyproject, ruff, pytest) and the workflows.
- `feed/scripts/snapshot.py`: fetch every source in `docs/SOURCES.md` (discovering PDF links from their parent pages) and save raw HTML/PDF to `feed/fixtures/<date>/`.
- Run it locally **and** from a GitHub Actions runner (`snapshot.yml`, manual trigger) to confirm no city blocks datacenter IPs.
- Resolve every **Confirm** in `docs/SOURCES.md`: Kirkland format, Pointe-Claire's current outdoor page, DDO state class names, DDO Wed/Sat/Sun times, Dorval PDF grid layout (render page 1 to PNG and look at it).
- **Done when:** fixtures are committed, `docs/SOURCES.md` has no open **Confirm** items, and there is a go / no-go on Actions IPs (fallback: run the job on your Mac with `launchd` and push the JSON).

### M1. Feed v1: live status
- Facilities catalogue (`config/facilities.yaml`, with lat/lng set by hand).
- Status parsers: Dorval, DDO outdoor, Pointe-Claire outdoor (+ Montreal park pages if wanted).
- JSON Schema, validation, stale handling, publish to Pages, cron workflow.
- **Done when:** `pytest` passes against fixtures, `feed.json` validates, a deliberately broken source yields `ok: false` with last good data kept.

### M2. Feed v2: schedules
- Beaconsfield weekly HTML table; DDO and Dorval-outdoor rules; PDF pipeline (pdfplumber tier, then LLM fallback) for Dorval covered rink, Bob-Birnie and Beaconsfield next week; holiday overrides; taxonomy.
- **Done when:** for one real week per source, output matches a golden JSON you checked by hand once; unmatched labels are logged; API cost is logged per run.

### M3. App shell
- Xcode project in `app/`, Horizon dependency, `FeedClient`, `FeedStore`, Now, Schedule, Rink detail, Rinks with favourites, offline cache, pull to refresh, freshness labels.
- **Done when:** screens match the mockup; the app works in airplane mode from cache; now/next logic has unit tests with a frozen clock; VoiceOver reads every control.

### M4. Reminders, Calendar, Share
- One-off and weekly reminders, lead times, cancellation check after refresh, EventKit, ShareLink.
- **Done when:** unit tests cover rule → occurrence expansion (including DST and holiday overrides), the 64-notification cap, and cancellation; a manual test script passes on device.

### M5. Map
- MapKit screen, layers, Home coordinate setting, "Closest to home".
- **Done when:** all facilities plot correctly and the layer filter matches the Now screen's data.

### M6. Family release
- App icon in the Horizon family style (circle + waterline; ice under the line), TestFlight "Family" group, family favourites wired from the feed.
- **Done when:** installed on every family phone.

### Later
Home Screen widget (next family skate, favourite rink status) · push alert when a favourite outdoor rink flips to open (needs APNs from the feed job) · Apple Watch complication · French UI · more cities (Pierrefonds, Senneville).

---

## 8. Risks

| Risk | Mitigation |
|---|---|
| Cities change markup, URLs and PDF names each season | Discover links from parent pages; fixture tests; per-source `ok` flags; unmatched-label log. |
| City sites block GitHub's IPs | M0 checks it. Fallback: run the job on your Mac with `launchd`. |
| GitHub skips scheduled runs | Seen Dec 1 to 3, 2026: 2 of about 120 `*/20` runs started, both late, and moving to :17/:47 didn't help. Since Dec 3, cron-job.org starts the workflow (workflow_dispatch) every 30 minutes with a fine-grained token limited to this repo's Actions. GitHub's cron stays as a backup and a manual Run workflow always builds. Setup is in the comment at the top of `feed.yml`. The token expires at the end of the season; cron-job.org emails when its calls fail. |
| PDF extraction mistakes | Validation, golden tests, `PDF` badge in the app, "View original" link everywhere. |
| Status pages go stale (Pointe-Claire still shows 2023-24) | Show the city's own timestamp when published; grey out after 24 h. |
| iOS background refresh is not guaranteed | Reminders are rebuilt on every foreground refresh too; "cancelled" alerts are best effort and the UI says so. |
| TestFlight builds expire after 90 days | Calendar reminder for a mid-season rebuild. |

---

## 9. Open questions

Defaults Claude Code should use unless you say otherwise:
1. **Home location:** a Home coordinate set once in Settings (no location permission).
2. **DDO parks:** show all of them, favourites first.
3. **Pierrefonds-Roxboro and L'Île-Bizard:** include via montreal.ca park pages (the open data XML is gone; see SOURCES.md section 12).
4. **Claude API for PDF fallback:** used only if `ANTHROPIC_API_KEY` is set; otherwise the pdfplumber tier alone runs and failures mark the source stale.

---

## 10. Kickoff prompts

See `docs/KICKOFF.md`.
