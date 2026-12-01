# Shinny sources: what each city page actually contains

Checked live on **Dec 1, 2026** (DOM inspected in a real browser). Selectors below are real. Anything marked **Confirm** still needs a look from your Mac in Milestone 0.

General rules for every source:
- Discover PDF links from the parent page on every run (match link text). File names change weekly or monthly.
- Parse status from **CSS classes**, not words. Dorval prints "Fermée" on its English page.
- City pages rarely include a year. Infer it from the run date and handle the Dec to Jan rollover.

---

## 1. Dorval: conditions page (status)

`https://www.ville.dorval.qc.ca/en/leisure-and-culture/sport-and-leisure-activities/winter-facilities-conditions`

Structure
- Sections: `.c-section-header__title` = "Outdoor Rinks and Ice surfaces", "Snow Hills", "Winter Trails". Only take cards that come after the first heading and before "Snow Hills".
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

Outdoor rink hours (page text, use as a rule): Mon to Fri 5 to 9 PM, Sat and Sun 9 AM to 9 PM.

PDF links on this page (match by link text):
- "Detailed schedule - 2026-2027 Season" → `/storage/app/media/loisirs-et-culture/patinoire-refrigeree-couverte/horaire_covered_rink_winter_2026-2027-web.pdf`
- "Holiday Schedule (December 21 to January 3)" → `.../horaire_covered_rink_holiday2026-2027-web.pdf`
- "Rules - Family hockey", "Rules - Shinny hockey", "Rules - Stick and Puck/Ring", "Rules - Recreational ringette", "Rules - Recreational skating", "General rules" (repeated per card; dedupe by URL).

## 2. Dorval: covered rink season PDF (sessions)

From a text extraction (column alignment partly lost, so **Confirm** visually):
- Weekly **template grid**, header "Horaire hiver 2026-2027", no explicit start/end dates. Columns Monday to Sunday (bilingual: Lundi / Monday ...).
- Fixed time rows: 9:00–10:30, 10:45–12:15, 12:30–14:00, 14:15–15:45, 16:15–17:30, 17:45–19:15, 19:30–21:00.
- Labels are bilingual: `Patinage libre / Recreational skating`, `Hockey familial / Family hockey`, `Hockey libre / Shinny hockey`, `Bâton et rondelle/anneau / Stick and Puck/Ring`, `Ringuette libre / Recreational ringette`, `Entretien / Maintenance`, `FERMÉ / CLOSED`.
- Legend ages: Family hockey = 11 and under with an adult. Stick and Puck/Ring = 12+. Shinny = 12+. Skating and ringette = all.
- Footnote: ice maintenance between every slot.
- Plain text extraction could not place the Fri/Sat/Sun cells of the 10:45 row. **Use word coordinates (pdfplumber) or vision**, never flattened text.
- It's a season template: parse once per PDF hash, then expand to dates. Holiday PDF overrides it Dec 21 to Jan 3.

## 3. Dorval: holiday PDF

Same grid style, "Horaire du temps des Fêtes 2026-2027", **Dec 21 to Jan 3**. Extra quirks: a merged "Noon to 5 PM" skating block spanning cells, "(jusqu'à midi) / (until noon)" notes, and `FERMÉ / CLOSED` days. **Confirm** whether the columns are weekdays repeated for two weeks or actual dates.

---

## 4. Beaconsfield: public activities page (sessions, current week)

`https://www.beaconsfield.ca/en/culture-and-leisure/leisure-and-community-life/public-activities-schedule`

- Each facility is a `.c-rubric-card`. Arena card title: `h2.c-rubric-card__title` = "Arena schedule from November 30 to December 6" (no year).
- The card holds one `table` (inside `div.table-wrapper`):
  - `td.table-header` (colspan 2): "Arena schedule"
  - `td.table-secondary-header` (colspan 2): weekday name ("Monday" ...)
  - Session rows: `<td>LABEL</td><td>HH:MM - HH:MM</td>` (24 h). Labels can contain `<br>`, `<strong>*</strong>` and trailing spaces.
  - Empty days: `<td colspan="2">NO PUBLIC ACTIVITY</td>`.
- Leading `*` means online registration required (Amilia). Keep it as `registration: true`.
- Ignore the Pool and Gymnasium cards.

Real Arena table, Nov 30 to Dec 6, 2026 (good golden test):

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

- Text list, three sections: Piscine/Pool, Gymnase/Gym, **Aréna/Arena**. Days as `LUNDI | MONDAY`.
- Labels French first: `PATIN LIBRE | PUBLIC SKATE`, `* HOCKEY SHINNY ADULTE (15+)`, `* HOCKEY SHINNY 35+`, `* HOCKEY SHINNY JUNIOR (8-14)`, `* MINI HOCKEY/RINGUETTE (4-7)`, `PATIN ARTISTIQUE | FIGURE SKATE`.
- Times sit in a separate column: pair label and time by y-position, not by order in the text.
- No-activity marker has lost spaces: `PASD’ACTIVITÉ LIBRE` / `NOPUBLICACTIVITY`. Normalize by removing spaces before matching.
- Header "07 DE - 13 DE" (French month abbreviation), version stamp `(Version : 2026/11/30)`.
- Can include a holiday flyer page, e.g. `LES LUTINS AVENTURIERS | THE ADVENTURING ELVES` Sun Dec 13 14:00–15:50 (a themed public skate). Map unknown labels to `other` and log them.

## 6. Beaconsfield: outdoor rinks

`https://www.beaconsfield.ca/en/outdoor-rinks-and-ski-trails` lists no rinks and no status. App shows "No live status, check in person".

---

## 7. DDO: outdoor conditions (status)

`https://parcs.ddo.qc.ca/en/EtatInstallations/Sports/winter` (Soluqual platform; French at `/fr/...`)

- 6 `table.etat-table`, one per activity group. Group name in `th.group-name` (e.g. "Cross-country skiing", "Hockey rink", "Public skating", "Skating rink", "Toboggan hills").
- Each `tbody tr` is one facility:
  - **Status = row class** `etat-<State>`. Seen: `etat-Close`. Expect `etat-Good` and `etat-Passable` (**Confirm** exact spellings once rinks open).
  - Park name: the row's `th` text.
  - Per-row inspection time: `th[title]` = "Inspected: Wednesday March 25, 4:27 PM" (no year).
  - The three `span.etat-pastille-good|passable|closed` cells are the legend, present on every row. Ignore them.

```html
<tr class="etat-Close row-hover">
  <th title="Inspected: Wednesday March 25, 4:27 PM">Park Centenaire William-Cosgrove </th>
  <td class="hidden-mobile"><span class="etat-pastille fa fa-circle etat-pastille-good" title="Good"></span></td>
  ...
</tr>
```

Parks listed: Coolbrooke, Edward Janiszewski, Elm, Fairview, Frederick-Wilson, Lake Road, Pinecrest, Spring Garden, Sunnybrooke, Terry-Fox, Thornhill, Westminster, Westwood, Centenaire William-Cosgrove. Key facilities by `(group, park)`.

## 8. DDO: arenas (sessions by rule)

`https://ville.ddo.qc.ca/en/play/sports-and-leisure/arenas-and-skating-rinks/`

Text only: Public skating for all on Wednesdays, Saturdays and Sundays, Sep 9, 2026 to May 15, 2027. Adult public skating Tue and Thu 10 to 11 AM, Sep 8 to May 13. **Confirm** the Wed/Sat/Sun times (likely in an accordion). Store as `config/rules.yaml` and hash the paragraph to detect edits.

---

## 9. Pointe-Claire: Bob-Birnie Arena (sessions)

`https://www.pointe-claire.ca/en/culture-sports-and-recreation/sports-and-leisure/bob-birnie-arena-services-and-activities`

- Public skating: monthly PDF, link text "Public Skating Schedule - November 2026" → `/assets/images/Documents/1126_Horaire_EN.pdf` (looks like `MMYY_Horaire_EN.pdf`, but discover it).
- PDF: text-based month calendar, Sunday to Saturday columns, each cell = date number + times like `1PM – 2:20PM`, `11AM – 12:20PM`, `7PM – 8:20PM`, or `NO SKATING`.
- Family Hockey (12 and under, with an adult 16+), Hockey 12+, Stick and Puck: page says none are offered now and special schedules come "during the Holiday Break". Store the page sentence as a notice and watch for new PDF links.

## 10. Pointe-Claire: outdoor rinks (status)

`https://pointe-claire.ca/en/external-rinks` still shows 2023-24 content. **Confirm** the current page. Old format: table Location | Facility | Status ("CLOSED"), plus "Last modification: March 25 – 8:54 a.m.". Parks: Pointe-Claire Village (refrigerated oval), Valois (refrigerated), Northview, Ovide, Hermitage, Du Voyageur, Clearpoint, Cedar Park Heights, Arthur-E.-Séguin, Alexandre-Bourgeau.

## 11. Kirkland: arena

`https://www.ville.kirkland.qc.ca/culture-and-recreation/open-activities/skating-and-hockey-arena`

**Unknown.** Couldn't load it from the research sandbox (the site returned a client error). Inspect from the Mac in M0.

## 12. Bonus: Montreal open data (Pierrefonds-Roxboro, L'Île-Bizard)

Dataset `https://donnees.montreal.ca/en/dataset/patinoires`. XML feed with `nom`, `arrondissement`, `date_maj`, `ouvert`, `deblaye`, `arrose`, `resurface`, `condition`. Filter to West Island boroughs.
