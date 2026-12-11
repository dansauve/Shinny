# Shinny sources: what each city page actually contains

First checked live on **Dec 1, 2026** (DOM inspected in a real browser). Every item below was then confirmed against the M0 fixtures in `feed/fixtures/2026-12-01/` (index in `manifest.json`: URL, status, sha256, content type). Re-capture with `uv run python scripts/snapshot.py` from `feed/`. Saved pages have the cities' Google Maps keys replaced with `REDACTED_GOOGLE_API_KEY` so GitHub's secret scanning stays quiet; the manifest's sha256 is still the server's original, and `redacted_keys` says how many were replaced.

General rules for every source:
- Discover PDF links from the parent page on every run (match link text). File names change weekly or monthly. The link rules live in `feed/shinnyfeed/sources/registry.py`.
- Parse status from **CSS classes**, not words. Dorval prints "Fermée" on its English page.
- City pages rarely include a year. Infer it from the run date and handle the Dec to Jan rollover.

## How pages map to the feed (M1)

`feed.json` `sources` are logical sources built from one or more fetched pages (`shinnyfeed/sources/status.py`):

| Feed source | Pages (registry ids) | Facilities |
|---|---|---|
| `dorval-conditions` | `dorval-conditions` | 6 ice cards, keyed by `aria-controls` |
| `ddo-outdoor-status` | `ddo-outdoor-en` | 14 parks |
| `pointe-claire-outdoor-status` | `pointe-claire-outdoor` | 10 parks (`unknown` until the city publishes a table) |
| `kirkland-outdoor-status` | `kirkland-outdoor` (JSON) | 5 parks, keyed by the JSON `id` (section 13) |
| `montreal-pfdrox-status` | 6 `montreal-lieu-*` pages | 6 Pierrefonds-Roxboro parks |

Beaconsfield's 6 outdoor rinks (section 6), Sainte-Anne-de-Bellevue's 2 (section 15) and Baie-D'Urfé's 3 (section 16) are in the catalogue with no status source.

DDO, Kirkland and Montreal parks are **one facility per park**, not per rink. `state` is the best state among the park's ice rows (good > open > fair > poor > closed > unknown) and `rawLabel` keeps the detail, e.g. `Hockey rink: Closed · Public skating: Good`. `cityUpdatedAt` is the latest stamp among those rows. DDO skiing and toboggan rows are ignored.

A source is accepted only if every catalogued facility for it gets exactly one status. A page that loses a rink fails validation and the source goes stale instead of publishing a partial list. New rinks the catalogue doesn't know produce a warning in `build-log.json`; add them to `feed/config/facilities.yaml`.

## Schedule sources (M2)

| Feed source | Reads | Reader | Facility |
|---|---|---|---|
| `beaconsfield-weekly-html` | Arena table on the public activities page | `sources/beaconsfield.py` | beaconsfield-arena |
| `beaconsfield-next-week-pdf` | "upcoming complete public activity schedule" PDF | `pdf/weekly_list.py` | beaconsfield-arena |
| `dorval-covered-season-pdf` | "Detailed schedule" PDF (weekly template) | `pdf/grid.py` | dorval-covered-rink |
| `dorval-covered-holiday-pdf` | "Holiday Schedule" PDF; replaces the season for its dates | `pdf/grid.py` | dorval-covered-rink |
| `bob-birnie-monthly-pdf` | "Public Skating Schedule - <Month>" PDF | `pdf/month.py` | bob-birnie-arena |
| `bob-birnie-holiday-pdf` | "holiday public activities schedule" PDF (added to the monthly skating) | `pdf/month.py` | bob-birnie-arena |
| `ddo-arenas-rule` | `config/rules.yaml`, watching the arenas page text | `sources/rules.py` | ddo-civic-centre-arenas |
| `kirkland-arena-rule` | `config/rules.yaml`, watching the arena page text (optional: Cloudflare sometimes challenges the page) | `sources/rules.py` | kirkland-arena |
| `kirkland-holleuffer-pdf` | Holleuffer "Skating Rink Schedule" PDF (weekly template, colour-coded); only while the rink's status is open (section 14) | `pdf/color_grid.py` | kirkland-holleuffer-park |
| `dorval-outdoor-rule` | `config/rules.yaml`, watching the hours text; only for rinks whose status isn't closed | `sources/rules.py` | the 5 Dorval outdoor surfaces |

Every reader's output is checked against hand-made tables (`feed/tests/test_schedule_readers.py`) and frozen in `feed/tests/golden/`. The extracted tables to confirm once against the PDFs are in `docs/PDF_CHECK.md`. Schedule sources are read when their last read is 11 or more hours old (so twice a day); an unchanged PDF (same sha256) is never re-parsed, unless `config/taxonomy.yaml` changed since its last parse. Session ids are `sha1(facility|start|activity|title)[:12]`: the title is part of it because Bob-Birnie runs ringette and figure skating at the same time on Dec 22 and 29.

## Access from datacenter IPs (M0)

Fetched from a cloud container (not a home connection) with `User-Agent: ShinnyFeed/1.0 (+https://github.com/dansauve/Shinny)`, robots.txt checked:

| Source | Result |
|---|---|
| Dorval, Beaconsfield, Pointe-Claire, DDO (city + Soluqual), montreal.ca | 200 |
| Sainte-Anne-de-Bellevue, Baie-D'Urfé (home connection, Dec 3) | 200. Not yet checked from a GitHub runner. |
| Kirkland (`ville.kirkland.qc.ca`) | **403 Cloudflare challenge** (`cf-mitigated: challenge`). GitHub's runner got 200 on Dec 3 (last row). |
| Kirkland outdoor status JSON (`/rinks-page/api/v1/rinks/`), Dec 2 | **200 JSON** from a cloud fetch tool (not the ShinnyFeed User-Agent), while the outdoor rinks HTML page got 403 in the same run. 200 on GitHub's runner on Dec 3. |
| Kirkland outdoor rinks page and `/client_file/upload/` PDF, Dec 3, home connection | Page: **403 challenge to curl, 200 to httpx** (the snapshot script), same User-Agent, minutes apart: Cloudflare filters on the client, not only the IP. PDF: **200** to both, with `Last-Modified`. |
| Every source, GitHub runner (`snapshot.yml` run 47173976552), Dec 3 | **200**, all four Kirkland URLs included: the arena page, the outdoor rinks page, the status JSON and the Holleuffer PDF. Both pages were the real pages, not challenge pages. The Holleuffer PDF was found from its image link (no `last_known` needed) and is byte for byte the Dec 3 fixture; the arena page's watched text matches the `sha` in `rules.yaml`. |

So Cloudflare's filtering on Kirkland depends on the client and the day, not just datacenter versus home: 403 to a cloud container on Dec 1 and to curl at home on Dec 3, 200 to httpx at home and on GitHub on Dec 3. The build reads Kirkland's pages when they answer and treats them as optional when they don't (sections 11 and 14), so a challenge on some later day degrades to warnings, not missing data. GitHub runners themselves are checked with `snapshot.yml` (see the end of this file).

---

## 1. Dorval: conditions page (status)

`https://www.ville.dorval.qc.ca/en/leisure-and-culture/sport-and-leisure-activities/winter-facilities-conditions` · fixture `dorval-conditions/page.html`

Structure
- Sections: `.c-section-header__title` = "Outdoor Rinks and Ice surfaces", "Snow Hills", "Winter Trails". Only take cards that come after the first heading and before "Snow Hills" (the page has 13 cards in total; the first 6 are ice).
- One facility per `.c-rubric-card`.
- Name: `h2.c-rubric-card__title`. Address (optional): `span.c-rubric-card__surtitle`.
- Status: `.c-rubric-card__header .c-state` has modifier class `c-state--open` or `c-state--closed`. Label text in `.c-state__title`.
- Stable ID: the header's `aria-controls` attribute.
- No "last updated" timestamp on the page.

| aria-controls | Name | Status on Dec 1 |
|---|---|---|
| `accordion-content-refrigerated-covered-rink` | Refrigerated Covered Rink (1440 Dawson Avenue) | Open |
| `accordion-content-outdoor-ice-rink-parkfield-avenue` | Surrey Aquatic and Community Centre Outdoor Ice Rink (1945 Parkfield Avenue) | Closed |
| `accordion-content-outdoor-ice-rink-stream-avenue` | Courtland Park Outdoor Ice rink (291 Stream Avenue) | Closed |
| `accordion-content-outdoor-ice-rink-st-charles-avenue` | Saint-Charles Parc Outdoor Ice Rink (88 Saint-Charles Avenue) | Closed |
| `accordion-content-ice-surface` | Pine Beach Park Ice surface | Closed ("Fermée") |
| `accordion-content-ice-surface-arboretum` | Arboretum Trail Ice surface | Closed |

Confirmed against the fixture: identical to the table above.

Real card markup (attributes trimmed):
```html
<div class="c-rubric-card">
  <div class="c-rubric-card__header || js-accordion-toggle" aria-controls="accordion-content-refrigerated-covered-rink">
    <div class="c-rubric-card__text">
      <span class="c-rubric-card__state-heading">
        <span class="c-state c-state--open c-state--title-only"><span class="c-state__title">Open</span></span>
      </span>
      <span class="c-rubric-card__surtitle">1440 Dawson Avenue</span>
      <h2 class="c-rubric-card__title">Refrigerated Covered Rink</h2>
    </div>
  </div>
</div>
```

Outdoor rink hours: printed inside each of the 5 outdoor cards (the 3 rinks plus Pine Beach and Arboretum) as "Monday to Friday: 5 p.m. to 9 p.m. / Saturday and Sunday: 9 a.m. to 9 p.m." Use as a rule; hash that text per card to catch edits.

PDF links on this page (match by link text):
- "Detailed schedule - 2026-2027 Season" → `/storage/app/media/loisirs-et-culture/patinoire-refrigeree-couverte/horaire_covered_rink_winter_2026-2027-web.pdf`
- "Holiday Schedule (December 21 to January 3)" → `.../horaire_covered_rink_holiday2026-2027-web.pdf`
- "Rules - Family hockey", "Rules - Shinny hockey", "Rules - Stick and Puck/Ring", "Rules - Recreational ringette", "Rules - Recreational skating", "General rules" (repeated per card; dedupe by URL). **Three of the repeated rules links are broken on the city's side (404):** `rules_family__hockey.pdf`, `rules__hockey_libre.pdf`, `rules_stick_ring.pdf`. Working twins exist with slightly different names (`rules_family-hockey.pdf`, `rules_hockey-libre.pdf`, `rules_stick-ring.pdf`). Link only the URLs that answer 200. Rules PDFs are recorded as links, not downloaded.

## 2. Dorval: covered rink season PDF (sessions)

Fixture `dorval-conditions/season__horaire_covered_rink_winter_2026-2027-web.pdf`. 1 page, 1728 x 2592 pt, text-based.

Confirmed by rendering page 1:
- Weekly **template grid**, "Horaire hiver 2026-2027 / 2026-2027 Winter Schedule". No start/end dates printed: treat the season as running until the PDF changes, and let holiday PDFs override.
- Every cell is a **filled vector rectangle** (`page.rects`), 197 pt wide. Merged cells are one taller rectangle (e.g. 288 pt = 2 rows). The fill colour matches the legend: family hockey (0.96, 0.56, 0.51), stick and puck (0.51, 0.74, 0.79), skating (0.98, 0.86, 0.64), maintenance and closed are dark grey. **Reader design:** take the cell rectangles, assign words to the rectangle that contains them, map the rectangle's x to a weekday (header words `MONDAY`... at x 351, 546, 722, 931, 1147, 1326, 1536) and its top/bottom to the time-row bands (the black row-header rectangles at x=53, each 144 pt tall starting at y=775).
- Time rows: 9:00–10:30, 10:45–12:15, 12:30–14:00, 14:15–15:45, 16:15–17:30, 17:45–19:15, 19:30–21:00.
- Ages (legend): family hockey = 11 and under with an adult; stick and puck/ring = 12+; shinny = 12+; skating and ringette = all.
- Footnote: ice maintenance between every slot.

Golden template (read off the render; encode as the M2 golden test). FH = family hockey, SK = recreational skating, SP = stick and puck/ring, SH = shinny, RG = recreational ringette, MT = maintenance:

| | Mon | Tue | Wed | Thu | Fri | Sat | Sun |
|---|---|---|---|---|---|---|---|
| 9:00–10:30 | MT (merged 2 rows) | SK | SK | MT (merged 2 rows) | SK | FH | SK |
| 10:45–12:15 | MT | SP | SP | MT | SP | SP | FH |
| 12:30–14:00 | SP | SK | MT | SK | SP | SK | SP |
| 14:15–15:45 | SK | SP | SK | SP | SK | SH | SH |
| 16:15–17:30 | FH | SK | FH | FH | RG | FH | SK |
| 17:45–19:15 | SP | FH | SK | SP | FH | SK | FH |
| 19:30–21:00 | SH | SH | SH | SK | SH | SP | SK |

## 3. Dorval: holiday PDF

Fixture `dorval-conditions/holiday__horaire_covered_rink_holiday2026-2027-web.pdf`. Same page size and cell-rectangle structure. "Horaire du temps des Fêtes 2026-2027 (21 décembre au 3 janvier)".

Confirmed by rendering page 1:
- Columns are **weekdays, not dates**. One template applies to both weeks: Mon Dec 21 to Sun Dec 27 and Mon Dec 28 to Sun Jan 3. So Thursday = Dec 24 and Dec 31, Friday = Dec 25 and Jan 1.
- Row bands are **not uniform** here (144 to 178 pt). Read them from the row-header rectangles, never assume a fixed height.
- Merged cells: Mon 9:00–12:15 maintenance; Thu 12:30–21:00 closed; Fri all day closed; Sat 9:00–12:15 and 17:45–21:00 closed; Sun one skating block 9:00–21:00.
- In-cell time overrides beat the row times: Sat "Midi à 17 h / Noon to 5 p.m." skating; Thu "(jusqu'à midi) / (until noon)" stick and puck, so 10:45–12:00.
- `FERMÉ / CLOSED` cells produce no sessions.

Golden template:

| | Mon | Tue | Wed | Thu | Fri | Sat | Sun |
|---|---|---|---|---|---|---|---|
| 9:00–10:30 | MT (merged) | SK | SK | SK | CLOSED (all day) | CLOSED (merged) | SK 9:00–21:00 (merged all day) |
| 10:45–12:15 | MT | SP | SP | SP until 12:00 | | CLOSED | |
| 12:30–14:00 | SP | SK | MT | CLOSED (merged to 21:00) | | SK 12:00–17:00 (merged) | |
| 14:15–15:45 | SK | SP | SK | | | | |
| 16:15–17:30 | FH | SK | FH | | | | |
| 17:45–19:15 | SP | FH | SK | | | CLOSED (merged) | |
| 19:30–21:00 | SK | SH | SH | | | | |

---

## 4. Beaconsfield: public activities page (sessions, current week)

`https://www.beaconsfield.ca/en/culture-and-leisure/leisure-and-community-life/public-activities-schedule` · fixture `beaconsfield-schedule/page.html`

- Each facility is a `.c-rubric-card`. Arena card title: `h2.c-rubric-card__title` = "Arena schedule from November 30 to December 6" (no year). A first card, "Complete public activity schedules from November 30 to December 13", holds the PDF links.
- The card holds one `table` (inside `div.table-wrapper`):
  - `td.table-header` (colspan 2): "Arena schedule"
  - `td.table-secondary-header` (colspan 2): weekday name ("Monday" ...)
  - Session rows: `<td>LABEL</td><td>HH:MM - HH:MM</td>` (24 h). Labels can contain `<br>`, `<strong>*</strong>` and trailing spaces.
  - Empty days: `<td colspan="2">NO PUBLIC ACTIVITY</td>`.
- Leading `*` means online registration required (Amilia). Keep it as `registration: true`.
- The card's own link over its table, "* Online registration is required for Shinny Hockey periods.", goes to the city's Amilia program for these periods (`https://app.amilia.com/store/en/loisirs-ville-de-beaconsfield/shop/programs/137436`, "Public Activities Fall 2026" on Dec 11; the Dec 1 fixture links the `/store/fr/` twin). The parser takes the card's first link whose words say registration (or inscription) and puts it on every `*` session as `registrationUrl`. Read it every run: the program number will change with the season. A card with `*` sessions and no such link warns in the build log. The next-week PDF only prints "Mandatory online registration to Shinny Hockey periods", so its sessions take the same link from the page they hang from (kept with the PDF's parse until the PDF changes). Amilia's per-activity API needs a token, so the program page is as close as the feed links.
- Ignore the Pool and Gymnasium cards.

Real Arena table, Nov 30 to Dec 6, 2026 (golden test; the fixture matches it row for row):

| Day | Label | Time |
|---|---|---|
| Monday | * ADULT SHINNY HOCKEY (15+) | 11:30 - 12:50 |
| Monday | FIGURE SKATE | 13:00 - 14:20 |
| Tuesday | NO PUBLIC ACTIVITY | |
| Wednesday | FIGURE SKATE | 06:30 - 07:50 |
| Wednesday | * ADULT SHINNY HOCKEY (15+) | 11:30 - 12:50 |
| Wednesday | PUBLIC SKATE | 13:00 - 14:20 |
| Thursday | NO PUBLIC ACTIVITY | |
| Friday | FIGURE SKATE | 07:30 - 08:50 |
| Friday | * SHINNY HOCKEY 35+ | 11:30 - 12:50 |
| Friday | * MINI SHINNY / RINGUETTE (4-7) | 17:00 - 17:50 |
| Friday | * JUNIOR SHINNY HOCKEY (8-14) | 18:00 - 18:50 |
| Friday | PUBLIC SKATE | 19:00 - 20:20 |
| Friday | * ADULT SHINNY HOCKEY (15+) | 20:30 - 21:20 |
| Saturday | NO PUBLIC ACTIVITY | |
| Sunday | PUBLIC SKATE | 14:00 - 15:50 |

PDF links (match by link text):
- "Consult the complete public activity schedule from November 30 to December 6" → `.../activites-libres/43-%2030NO-6DE.pdf`
- "Consult the upcoming complete public activity schedule from December 7 to December 13" → `.../activites-libres/44-%207DE-13DE.pdf`

## 5. Beaconsfield: weekly PDF (next week)

Fixtures `beaconsfield-schedule/next-week__44-_7DE-13DE.pdf` and `this-week__43-_30NO-6DE.pdf`. 2 pages, 792 x 612 pt (landscape letter); page 2 is fees and directives (ignore).

Confirmed by rendering page 1 and dumping word coordinates:
- Three columns: Piscine/Pool (left), **Aréna/Arena (middle)**, Gymnase/Gym (right). Arena words: labels right-aligned in x ≈ 285–430, times at x ≈ 437. The Gym column starts at x ≈ 540, so clip the arena to x < 535 and y < 360 (the notes box sits below).
- Day headings `LUNDI | MONDAY` at x ≈ 288. Labels French first: `PATIN LIBRE | PUBLIC SKATE`, `* HOCKEY SHINNY ADULTE (15+)`, `* HOCKEY SHINNY 35+`, `* HOCKEY SHINNY JUNIOR (8-14)`, `* MINI HOCKEY/RINGUETTE (4-7)`, `PATIN ARTISTIQUE | FIGURE SKATE`.
- Times sit in their own column and their baseline is up to 1 pt off the label's: pair label and time by y within ±2 pt, never by text order.
- No activity: `PAS D’ACTIVITÉ LIBRE` + `NO PUBLIC ACTIVITY`. With `extract_words` the spaces survive in both Dec fixtures. Still normalize by removing spaces before matching (older PDFs lost them).
- Times may lack a leading zero (`6:30 - 7:50` in week 43, `06:30 - 07:50` in week 44).
- Header "07 DE - 13 DE" (French month abbreviation), version stamp `(Version : 2026/11/30)`.
- Holiday flyer box on page 1 (x ≈ 560–760, y ≈ 440–560): `LES LUTINS AVENTURIERS | THE ADVENTURING ELVES`, Sun Dec 13 14:00–15:50, a themed public skate. The flyer title uses an overprinted fake-bold font, so `extract_words` returns `LLLLEEEESSSS`. Collapse runs of 4 repeated characters before matching, or read the same session from the arena column (it's listed there too, normal text). Map to `other` (or `public_skate` once taxonomy says so) and log it.

Golden arena week Dec 7 to 13 (from the fixture):

| Day | Label | Time |
|---|---|---|
| Mon | PATIN LIBRE \| PUBLIC SKATE | 10:00 - 10:50 |
| Mon | * HOCKEY SHINNY ADULTE (15+) | 11:30 - 12:50 |
| Mon | PATIN ARTISTIQUE \| FIGURE SKATE | 13:00 - 14:20 |
| Tue | NO PUBLIC ACTIVITY | |
| Wed | PATIN ARTISTIQUE \| FIGURE SKATE | 06:30 - 07:50 |
| Wed | * HOCKEY SHINNY ADULTE (15+) | 11:30 - 12:50 |
| Wed | PATIN LIBRE \| PUBLIC SKATE | 13:00 - 14:20 |
| Thu | NO PUBLIC ACTIVITY | |
| Fri | PATIN ARTISTIQUE \| FIGURE SKATE | 07:30 - 08:50 |
| Fri | PATIN LIBRE \| PUBLIC SKATE | 10:00 - 10:50 |
| Fri | * HOCKEY SHINNY 35+ | 11:30 - 12:50 |
| Fri | * MINI HOCKEY/RINGUETTE (4-7) | 17:00 - 17:50 |
| Fri | * HOCKEY SHINNY JUNIOR (8-14) | 18:00 - 18:50 |
| Fri | PATIN LIBRE \| PUBLIC SKATE | 19:00 - 20:20 |
| Fri | * HOCKEY SHINNY ADULTE (15+) | 20:30 - 21:20 |
| Sat | NO PUBLIC ACTIVITY | |
| Sun | PATIN ARTISTIQUE \| FIGURE SKATE | 11:00 - 11:50 |
| Sun | LES LUTINS AVENTURIERS \| THE ADVENTURING ELVES | 14:00 - 15:50 |

## 6. Beaconsfield: outdoor rinks

`https://www.beaconsfield.ca/en/outdoor-rinks-and-ski-trails` · fixture `beaconsfield-outdoor/page.html`. General conditions only (ice needs three days below -10°C, rinks lit on demand, may close without notice). It names no rinks and publishes no status, so the app shows "No live status, check in person".

The rinks are listed elsewhere on the city site (checked Dec 2, 2026):
- **Parks page** `https://www.beaconsfield.ca/en/culture-and-leisure/facilities-and-parks/parks-and-green-spaces`: one card per park with "Facilities and activities". Six list "Skating rink with boards".
- **Interactive map data** `https://www.beaconsfield.ca/api/v1/pois` (JSON, 78 points): the same six parks, and only those, carry the category `patinoire`, each with a `position`. Catalogue coordinates come from here (the park's pin, not the rink), except Beaconsfield Heights (45.4353, -73.8621) and Christmas (45.4197, -73.8780), whose rinks are mapped on OpenStreetMap (checked Dec 5, 2026).

| Facility id | Park | Address | Map pin |
|---|---|---|---|
| `beaconsfield-beacon-hill-park` | Beacon Hill | 100 Harwood Gate | 45.4391, -73.8428 |
| `beaconsfield-heights-park` | Beaconsfield Heights | 225 Evergreen | 45.4353, -73.8616 |
| `beaconsfield-briarwood-park` | Briarwood | 50 Willowbrook Avenue | 45.4323, -73.8386 |
| `beaconsfield-christmas-park` | Christmas | 422 Beaconsfield Blvd. | 45.4194, -73.8767 |
| `beaconsfield-drummond-park` | Drummond | 78 allée Sussex | 45.4300, -73.8576 |
| `beaconsfield-windermere-park` | Windermere | 303 Sherbrooke Street | 45.4365, -73.8730 |

These are catalogue entries only, with no feed source. If the city adds or drops a rink, update `feed/config/facilities.yaml` by hand (look for `patinoire` in `pois`). Windermere Park has a redesign in consultation (Oct 2026); recheck its rink next season.

---

## 7. DDO: outdoor conditions (status)

`https://parcs.ddo.qc.ca/en/EtatInstallations/Sports/winter` (Soluqual platform; French at `/fr/...`) · fixtures `ddo-outdoor-en/page.html`, `ddo-outdoor-fr/page.html`

- The first `table.etat-table` is the **legend** and has no `th.group-name`: skip it. It is also how the state classes were confirmed. Its rows are `etat-Good` "Good"/"Bonne", `etat-Passable` "Fair"/"Passable", `etat-Close` "Closed"/"Fermée". **Exact class names: `etat-Good`, `etat-Passable`, `etat-Close`.** Map to `good`, `fair`, `closed`; anything else → `unknown` and log.
- Then one `table.etat-table` per activity group, name in `th.group-name`: "Cross-country skiing", "Hockey rink", "Public skating", "Skating rink", "Toboggan hills" (French: "Ski de fond", "Patinoire hockey", "Patinage libre", "Anneau de glace", "Glissades"). Groups are sorted alphabetically per language, so key groups by the English page.
- Each `tbody tr` is one facility:
  - **Status = row class** `etat-<State>` (alongside `row-hover`).
  - Park name: the row's `th` text (trailing space; strip).
  - Per-row inspection time: `th[title]` = "Inspected: Wednesday March 25, 4:27 PM" (no year). French: "Inspection: mercredi 25 mars, 4 h 27  PM" (double space).
  - The three `span.etat-pastille-good|passable|closed` cells are the legend, present on every row. Ignore them.
- Page-level stamp: `.etat-lastupdate` = "Last update: Thursday March 26, 7:41 AM". On Dec 1 every row still carries last March's inspection: the season hasn't started. Infer the year as the latest date not after today (so "March 26" on Dec 1, 2026 = March 26, 2026, i.e. stale and greyed out by the app).

```html
<tr class="etat-Close row-hover">
  <th title="Inspected: Wednesday March 25, 4:27 PM">Park Centenaire William-Cosgrove </th>
  <td class="hidden-mobile"><span class="etat-pastille fa fa-circle etat-pastille-good" title="Good"></span></td>
  ...
</tr>
```

Rows on Dec 1: Hockey rink (11 parks: Coolbrooke, Edward Janiszewski, Elm, Fairview, Frederick-Wilson, Lake Road, Spring Garden, Sunnybrooke, Terry-Fox, Westminster, Westwood), Public skating (11: Coolbrooke, Edward Janiszewski, Elm, Fairview, Lake Road, Pinecrest, Spring Garden, Terry-Fox, Thornhill, Westminster, Westwood), Skating rink (Centenaire William-Cosgrove, Sunnybrooke), plus skiing and toboggan rows we ignore. Key facilities by `(group, park)`.

## 8. DDO: arenas (sessions by rule)

`https://ville.ddo.qc.ca/en/play/sports-and-leisure/arenas-and-skating-rinks/` · fixtures `2026-12-01/ddo-arenas/page.html`, `2026-12-04/ddo-arenas/page.html` (current)

Confirmed (plain page text, not in an accordion), under "Public skating for DDO residents":
- **Public skating for all, Sep 9, 2026 to May 15, 2027:** Saturdays 6:30 to 8:00 p.m.; Sundays 1:30 to 3:00 p.m.; Wednesdays 6:30 to 8 p.m.
- **Public skating for adults, Sep 8, 2026 to May 13, 2027:** Tuesday and Thursday 10 to 11 a.m.
- **Additional public skating sessions for all, Jan 8 to Feb 19, 2027:** Friday 6:00 to 7:00 p.m. Added to the page by Dec 4, 2026; the build's watch warning had flagged it.
- **Residents only** ("proof of residency required"). Cash at the door: residents $2 (5+), free under 5; non-residents $3. The app should show "DDO residents" on these sessions (put it in `title` or a notice).
- Helmets required 12 and under, who must be with a skater 13+.
- Rules PDF link text "Public Skating Rules" (hosted on `collab.ddo.qc.ca`, plain http).

Store as `config/rules.yaml`. Hash the text block from "Public skating for all" to "Tuesday and Thursday" to detect edits.

---

## 9. Pointe-Claire: Bob-Birnie Arena (sessions)

`https://www.pointe-claire.ca/en/culture-sports-and-recreation/sports-and-leisure/bob-birnie-arena-services-and-activities` · fixture `pointe-claire-bob-birnie/page.html`

Changed since the research pass: the page now links **December** and a **holiday PDF**.
- Link text "Public Skating Schedule - December 2026" → `/assets/images/Documents/1226_Horaire_EN.pdf` (pattern `MMYY_Horaire_EN.pdf`, but discover it).
- Link text "holiday public activities schedule" / "View the public activities schedule" (two links, same URL) → `/assets/images/Documents/Holiday_Public-Activities_2627_EN.pdf`.
- Page notice: "The Arena is offering a holiday public activities schedule from December 21, 2026 to January 2, 2027." Family Hockey, Hockey 12+ and Stick and Puck are listed as holiday-only activities.

**Monthly PDF** (fixture `monthly__1226_Horaire_EN.pdf`, 2 pages, 792 x 612; page 2 is rules, ignore). Confirmed by render:
- "PUBLIC SKATING / DECEMBER 2026", month calendar Sunday to Saturday, 5 week rows. Each cell: date number top right, then lines like `11AM – 12:20PM`, `7PM – 8:20PM`, `CLOSED`, `NO PUBLIC SKATING`.
- **Leading and trailing days from other months are printed in light grey** (Nov 29 and 30, Jan 1 and 2). Drop them: their date number is outside the month, or their text colour is grey.
- Fridays have a highlighted block "9AM – 10:20AM Skating for 55 years and over" (adult, 55+): separate session with `ageMin: 55`.
- Dec 21 to 23 and 28 to 30 add a second session `2:30PM – 3:50PM`. Dec 24, 25 and 31 are `CLOSED`.

**Holiday PDF** (fixture `holiday__Holiday_Public-Activities_2627_EN.pdf`, 2 pages). Confirmed by render:
- "BOB-BIRNIE ARENA – PUBLIC ACTIVITIES / HOLIDAYS 2026 - 2027". Calendar with **real dates** in each cell ("DEC. 20" ... "JAN. 2"), Sunday to Saturday, 2 weeks.
- Each cell is a list of `LABEL` + `h:mm AM – h:mm PM` pairs: `FAMILY HOCKEY`, `HOCKEY 12+`, `OPEN RINGETTE`, `PUBLIC FIGURE SKATING`. Thursday and Friday (Dec 24, 25, 31, Jan 1) are `CLOSED`. Sundays are empty.
- **Typo in the source:** Dec 30 "FAMILY HOCKEY 9:30 AM – 10:50 PM". Validation must catch an end time 12 hours past a plausible slot. Fix rule: if end − start > 6 h and flipping PM to AM gives a 0.5 to 3 h session, use that, and log it.
- Public skating during the holidays stays in the monthly PDF.

## 10. Pointe-Claire: outdoor rinks (status)

The old URL `https://pointe-claire.ca/en/external-rinks` now returns **404**. Current page (found through the sitemap):
`https://www.pointe-claire.ca/en/culture-sports-and-recreation/parks-and-outdoor-facilities/outdoor-rinks` · fixture `pointe-claire-outdoor/page.html`

Confirmed on Dec 1: **no per-rink status table yet.** The page says "Stay tuned for information regarding the opening dates for the 2026-2027 season!" Useful text:
- "Our rinks are open daily from 9 a.m. to 10 p.m." Maintenance Mon to Thu 3 to 10 p.m., Fri to Sun noon to 10 p.m. (use as a rule).
- Valois Park refrigerated rink has a weekend-morning pilot: Family Hockey (12 and under with an adult 16+), Public Skating, Family Stick & Puck/Ring. No times published yet.
- A "Rink Location and Conditions" section exists but holds no table or rink list today.

Parser plan for M1: look for a table with Location | Facility | Status (the 2023-24 format) and a "Last modification:" stamp. When none is present, emit `unknown` for each PC outdoor facility with `rawLabel: "Not yet published"`, keep `ok: true`, and re-snapshot once the city opens the rinks. Parks from the old page: Pointe-Claire Village (refrigerated oval), Valois (refrigerated), Northview, Ovide, Hermitage, Du Voyageur, Clearpoint, Cedar Park Heights, Arthur-E.-Séguin, Alexandre-Bourgeau.

## 11. Kirkland: arena

`https://www.ville.kirkland.qc.ca/culture-and-recreation/open-activities/skating-and-hockey-arena` · fixture `feed/fixtures/2026-12-02/kirkland-arena/page.html` (saved from Safari by Dan)

**Cloudflare, sometimes.** Cloudflare answered 403 with `cf-mitigated: challenge` to a cloud container on Dec 1, but GitHub's runner got the real page on Dec 3 (access table). We don't try to get past a challenge. (The outdoor rink status JSON on the same host has answered every time: section 13.)

Confirmed from the saved page: plain text, no PDF, no table of sessions. Each activity has a Fall and a Winter session with weekdays, times and dated exceptions, plus a "Special Schedule for School Holidays":

| Activity | Fall 2026 | Winter 2027 | Times | Exceptions |
|---|---|---|---|---|
| Adult and Tots Skating (free) | Sep 1 to Dec 17 | Jan 5 to Apr 1 | Tue, Thu 12:00 to 13:20 | Sep 22, Oct 22, Nov 3 |
| Public Skating (free) | Aug 29 to Dec 19 | Jan 9 to Apr 3 | Sat 19:00 to 20:15, Sun 14:00 to 15:45 | Oct 24 |
| Adult Shinny Hockey 18+ (online registration) | Aug 26 to Dec 16 | Jan 6 to Mar 29 | Mon, Wed 11:45 to 12:45 | Sep 7, Oct 12; Feb 15, Mar 1, 3, 29 |

School holidays: Sep 25, Nov 13 and Feb 5 (ringette 6 to 17 at 10:00, shinny 8 to 17 at 11:00, public skating 12:00 to 14:15); Feb 15 (public skating 12:00 to 13:45, ringette 14:00, shinny 15:00). Every date was checked against its printed weekday, which fixes Fall as 2026 and Winter as 2027.

Hockey sign-up is weekly on AccèsCité Loisirs (`https://mon.accescite.net/66102/en-ca/`, the page's own link), from Friday 9 a.m. for the following week until 11:15 a.m. on the day. The shinny rules carry it as `registrationUrl`.

Feed: `kirkland-arena-rule` in `config/rules.yaml` (weekly slots with `except` dates, one-off `dates`). Its watcher hashes the text from "Special Schedule for School Holidays" to the winter shinny exceptions (`sha` in rules.yaml, checked against the fixture by `tests/test_kirkland.py`). When the page answers, every schedule read checks the hash and the build log warns if the watched text changed. The watch is `optional`: when Cloudflare challenges the build, the rules still publish and the build log says they weren't checked. To re-check by hand: save the page again from a browser (or `snapshot.py --only kirkland-arena`) into a new fixture folder and run the test.

Holiday Skating (`/culture-and-recreation/events/holiday-skating`) is a single event this season: Sunday Dec 20, 14:00 to 15:45, Sports Complex Arena, admission a non-perishable food item, no registration. It is a one-off entry in `rules.yaml` (not watched; add next season's by hand). Kirkland has no other sessions from Dec 20 to Jan 4. The "Winter Skate Party" event is not covered.

## 12. Montreal: Pierrefonds-Roxboro (and L'Île-Bizard)

**The open data XML feed is gone.** Dataset `donnees.montreal.ca/en/dataset/patinoires` now has a single HTML resource pointing to `https://montreal.ca/conditions-des-patinoires-exterieures` ("La ressource HTML est temporaire"). That page lists 232 rinks city-wide, 20 per page. Its borough filter (`?dc_coverage.boroughs.code=PFDROX`) is **disallowed by montreal.ca/robots.txt** (`Disallow: /*?*dc_*`) and returned 500 anyway.

Use the park pages instead: `https://montreal.ca/lieux/<slug>`, which carry the same condition cards. Fixtures `montreal-lieu-<slug>/page.html` for the 6 Pierrefonds-Roxboro parks listed in the Sportplexe article: `parc-grier`, `parc-brook`, `parc-alexander`, `parc-de-roxboro`, `parc-de-la-rive-boisee`, `parc-da-ma-baie`.

Card markup (same on the conditions list and the park pages):
```html
<div class="encart border mb-4">
  <strong class="h4 mb-2">Patinoire avec bandes</strong>          <!-- rink type -->
  <div class="list-item-content">
    <div class="list-item-label">État de l'installation</div>
    Mis à jour le 4&nbsp;mars à 14&nbsp;h&nbsp;49                 <!-- city timestamp, no year -->
    <div class="mt-1"><span class="badge badge-danger">Fermé</span></div>
  </div>
</div>
```
Only `badge-danger` (Fermé) appears in Dec 1 fixtures. Expect other badge classes for open states once the season starts; map by class, log unknown classes, and confirm in-season.

That's 6 requests per run (polite enough at the status cadence, but consider every 40 to 60 minutes). L'Île-Bizard (`IBZSGV`) park slugs are not known yet: find them from the L'Île-Bizard borough's skating article in M1, or leave L'Île-Bizard out of v1.

Sportplexe Pierrefonds sessions: `https://montreal.ca/articles/patinage-libre-interieur-et-exterieur-pierrefonds-roxboro-11257` · fixture `montreal-sportplexe-pierrefonds/page.html`. Plain `table` elements with headers `Activité | Dates | Horaire | Tarification` under "Horaire régulier pour la glace 1" and "... glace 4", plus "Événements thématiques animés" (`Événement | Date | Horaire`). Text is French with date ranges like "Du 5 septembre au 27 décembre (sauf 24 et 25 décembre)" and times "Samedi : 19 h 30 à 21 h 15". Rule-like; parse in M2 if wanted.

## 13. Kirkland: outdoor rinks (status)

Page people see: `https://www.ville.kirkland.qc.ca/culture-and-recreation/winter-activities/outdoor-skating-rinks` (rinks open 8:00 to 22:45 daily, park chalet hours, a note on the refrigerated rink at Holleuffer Park). The status table on it is an iframe, `/rinks-page/?lang=en` (`?lang=fr` for French), whose script reloads a JSON file every minute.

The feed reads that JSON: `https://www.ville.kirkland.qc.ca/rinks-page/api/v1/rinks/` · registry id `kirkland-outdoor` (kind `json`, saved as `page.json`) · fixture `feed/fixtures/2026-12-02/kirkland-outdoor/page.json` · parser `sources/kirkland.py` · feed source `kirkland-outdoor-status`.

- **Access.** The JSON answered 200 from a datacenter on Dec 2 and from GitHub's runner on Dec 3 (see the access table). If it is ever blocked, the source simply goes stale and the app greys the 5 rinks out after 24 hours.
- robots.txt allows `/rinks-page/`. Response headers: `content-type: application/json`, `cache-control: public, max-age=0, s-maxage=300`, no ETag or Last-Modified.

```json
{"lastUpdated": "2026-12-02T18:10:27.067Z",
 "locations": [{"id": "holleuffer", "name": "Holleuffer", "boards": "open", "boardsIce": "good",
                "small": "n/a", "smallIce": "unknown"}, ...]}
```

- `boards` and `small` (rink with boards, small rink): `open`, `closed` or `n/a` (the park has no such rink). `boardsIce` and `smallIce`: `good`, `fair`, `poor` or `unknown`.
- The widget shows ice quality only on an open rink, and closed rinks still carry `good`. The parser does the same: open with a quality → `good` / `fair` / `poor`, open without one → `open`, closed → `closed`, any other value → `unknown` plus a warning. The park's state is the best of its rinks. `rawLabel` e.g. `Rink with boards: Open, good ice · Small rink: Closed`.
- `lastUpdated` (UTC, one stamp for all parks) → `cityUpdatedAt` in Toronto time.
- Parks are matched by `id` (`héritage` keeps its accent). An unknown `id` is a warning and fails validation (missing park), so the source keeps its last good data until `facilities.yaml` is updated.

Golden data, Dec 2, 2026 (city stamp 13:10 Toronto):

| Park | Rink with boards | Small rink | Feed state |
|---|---|---|---|
| Canvin | closed | closed | closed |
| Ecclestone | closed | closed | closed |
| Kirkland | closed | closed | closed |
| Holleuffer (refrigerated) | open, good ice | n/a | good |
| Héritage | closed | closed | closed |

Addresses come from the city's park directory PDF (`/client_file/upload/document/Parcs/V2-INVENTAIRE_PARCS_ANG-juin2021.pdf`). Coordinates are the park outlines' centres on OpenStreetMap (most of the rinks themselves aren't mapped there), except Ecclestone, at its chalet where the park paths meet (45.4632, -73.8574), and Kirkland Park, at the 81 Park Ridge building (45.4438, -73.8608). Checked Dec 5, 2026.

The refrigerated rink's weekly schedule PDF, linked from this page, is a sessions source: section 14.

## 14. Kirkland: Holleuffer refrigerated rink (sessions)

Page: the outdoor rinks page above · registry id `kirkland-outdoor-page` (kind `pdf-parent`, link rule `holleuffer`) · fixture `feed/fixtures/2026-12-03/kirkland-outdoor-page/` (page and PDF, saved by `snapshot.py`) · reader `pdf/color_grid.py` · feed source `kirkland-holleuffer-pdf`.

**The link has no text.** Under "Refrigerated Ice Rink at Holleuffer Park" ("consult the detailed schedule ... time slots reserved for hockey, ringette, as well as public skating") the page shows an image that links to the PDF:

```html
<a href="https://www.ville.kirkland.qc.ca/client_file/upload/2026VF_(3).pdf" target="_blank"><img src="/client_file/upload/horaire_patinoire_2026.png" width="100%"></a>
```

`links.find_pdf_links` matches an image link with no words on the image's alt text and file name, so the rule is `horaire.?patinoire|skating rink schedule`.

**Last known URL, in case the page is blocked.** The page is behind the same Cloudflare as the arena page (section 11): it challenged curl from home on Dec 3 but let httpx through, at home and on GitHub's runner the same day (access table). The PDF itself answers. So the link rule carries `last_known` (the URL above): the build discovers the link when the page loads and reads `last_known` only when the page can't be fetched, with a build-log warning every time. When the page does load and links a different file, the build reads that file and warns that `last_known` is out of date. A schedule posted under a new name while the page stays blocked would be missed: open the page in a browser now and then, and run `snapshot.py --only kirkland-outdoor-page` from home (httpx got through on Dec 3). `tests/test_holleuffer.py` fails if the saved page links somewhere other than `last_known`.

**The PDF.** One landscape page, "Horaire de la patinoire / Skating Rink Schedule", `Last-Modified` Dec 1, 2026. A weekly template with **no dates**: 7 day columns (grey header boxes, letter-spaced "L U N D I / M O N D A Y"), time labels 9:00 to 22:00 on the left, and coloured cells with only their times printed in them (plus an icon). The activity is the cell's **fill colour**, explained by the legend under the grid:

| Fill (RGB) | Legend | Feed |
|---|---|---|
| green (0.73, 0.87, 0.79) | HOCKEY & RINGUETTE LIBRE / SHINNY HOCKEY & RINGETTE | `shinny`, also `ringette`, "Shinny & Ringette" |
| yellow (0.97, 0.86, 0.54) | PATIN LIBRE / PUBLIC SKATING | `public_skate`, "Public Skate" |
| red (1.0, 0.34, 0.34) | (not in the legend) MAINTENANCE | nothing |

The reader takes colours and labels from the legend swatches, not from a fixed table, so a recoloured PDF still reads. Times come from the printed text: the cells are **not drawn to scale** (Monday's 9:00 to 13:00 cell is 126 pt per hour, 19:15 to 22:30 is 144). Validation: exactly one time range in each coloured cell, no time printed outside one, each day's cells in order without overlaps, every day has a cell.

**When it applies.** Nothing on the page or the PDF says when the schedule starts or ends, so, like Dorval's outdoor hours, sessions are published **only while Holleuffer's live status is open** (`open`, `good`, `fair` or `poor`; Kirkland's poor is an open rink with poor ice). Closed, unknown or stale status: no sessions, and the build log says why. If the status JSON is ever blocked, the sessions go with it; the app doesn't call reminded ones cancelled until the status is fresh again.

Golden data (the PDF of Dec 1, 2026; `H` Shinny & Ringette, `S` Public Skate), 33 sessions a week:

| Day | Sessions |
|---|---|
| Mon, Wed, Thu | 09:00–13:00 H · 14:00–17:15 H · 17:15–19:00 S · 19:15–22:30 H |
| Tue | 09:00–10:30 S · 10:30–13:00 H · 14:00–17:15 H · 17:15–19:00 S · 19:15–22:30 H |
| Fri | 09:00–10:30 S · 10:30–13:00 H · 14:00–19:00 H · 19:15–21:30 S · 21:30–22:30 H |
| Sat | 09:00–10:00 S · 10:20–13:30 H · 13:50–15:30 S · 15:45–20:00 H · 20:20–21:30 S · 21:30–22:30 H |
| Sun | 09:00–10:00 H · 10:20–13:30 S · 13:50–17:30 H · 17:50–20:00 S · 20:20–22:30 H |

## 15. Sainte-Anne-de-Bellevue: outdoor rinks

`https://ville.sainte-anne-de-bellevue.qc.ca/citoyens/loisirs-et-culture/installations-recreatives/parcs-municipaux` (French only) · registry id `sainte-anne-parks` (kind `html`, snapshot only) · fixture `feed/fixtures/2026-12-03/sainte-anne-parks/page.html`.

No arena. The city publishes no rink status, no rink hours and no skating schedule (checked Dec 3, 2026: the parks page, the sports grounds page, the seasonal programme, the sitemap's 575 URLs, and `/rinks-page/api/v1/rinks/`, which is 404 here even though the site runs on the same CMS as Kirkland's). The parks page names two parks with ice:

| Facility id | Park | Address | What the page says | OSM rink |
|---|---|---|---|---|
| `sainte-anne-aumais-park` | Aumais | 300, rue Cypihot | "une patinoire multi-saison"; a "patinoire 4 saisons" opened July 9, 2022 "qui donne la possibilité aux citoyens de patiner toute l'année" | 45.4384, -73.9286 (ice hockey pad) |
| `sainte-anne-harpell-park` | Harpell | 60, rue Saint-Pierre | "ses deux patinoires en saison hivernale" | 45.4062, -73.9514 (by Rue du Collège) |

The app shows "No live status, check in person" for both. Special skating events appear in the city's events (`/evenements/...`): Patin disco at Aumais, Fri Jan 29, 2027, 17:30 to 20:30, and Patin Saint-Valentin at Harpell, Fri Feb 12, 2027, 17:30 to 20:30. They are not in the feed. If the city adds or drops a rink, update `feed/config/facilities.yaml` by hand.

## 16. Baie-D'Urfé: outdoor rinks

`https://www.baie-durfe.qc.ca/en/the-town/page/baie-durfe-skating-rinks` (French twin `/fr/la-ville/page/patinoires-de-baie-durfe`) · registry id `baie-durfe-rinks` (kind `html`, snapshot only) · fixture `feed/fixtures/2026-12-03/baie-durfe-rinks/page.html`.

No arena. The page is a plain table (Skating rinks, Hours, Services) under "Open daily from mid-December to March, weather conditions permitting." No live status is published anywhere on the site; openings and closures show up as occasional news posts ("Closure of ice rinks"), which are not parsed. Each park page has a "View on map" Google Maps link; the table keeps those pins. The catalogue uses the rinks mapped on OpenStreetMap for Balsam (45.4181, -73.8992) and Picardy (45.4179, -73.9049), a few metres from the pins, and the court beside the Red Barn on OSM (45.4063, -73.9214). Checked Dec 5, 2026.

| Facility id | Park | Address | Hours (Dec 3, 2026) | Services | Map pin |
|---|---|---|---|---|---|
| `baie-durfe-balsam-park` | Balsam | Rue Balsam | daily 8 a.m. to 10 p.m. | Lighting and changing room; "equipped for hockey lovers" | 45.4178, -73.8989 |
| `baie-durfe-picardy-park` | Picardy | Rue Victoria | daily 8 a.m. to 10 p.m. | Lighting; two-foot boards, recreational skating only | 45.4180, -73.9046 |
| `baie-durfe-red-barn-park` | Red Barn | 20609 Lakeshore Road (the Red Barn, on OSM) | daily 8 a.m. to 10 p.m. | Lighting; the multi-sport court behind the Red Barn | 45.4059, -73.9217 |

A search engine's cached copy of the page gave 8 a.m. to 7 p.m., so recheck the hours each season. The hours are not turned into sessions: with no status to say a rink is open (Dorval's outdoor rule is gated on status), daily 8 to 10 sessions would show in early December before any ice exists.

---

## Checking GitHub's runners

`snapshot.yml` runs the same snapshot on a GitHub runner and uploads the files as an artifact (nothing is committed), with a status table in the run summary. GitHub only offers manual workflows that exist on the default branch (`main`), so push `.github/workflows/snapshot.yml` there first, then:

```
gh workflow run snapshot.yml --ref main
gh run watch
gh run download --name runner-fixtures
```

Last run: Dec 3, 2026 (run 47173976552), every source 200 (access table).
