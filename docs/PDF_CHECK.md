# PDF extraction check

What the coordinate readers extracted from each schedule PDF in `feed/fixtures/2026-12-01/`. Check each table once against the PDF (links below). Once you've confirmed a table, its golden file in `feed/tests/golden/` is the reference the tests hold the reader to.

`–` means a cell that produces no session (maintenance, closed). Titles are the cleaned English names the app shows; the raw label is kept in the feed as `rawLabel`.

## Dorval covered rink, 2026-2027 season (weekly template)

[PDF](https://www.ville.dorval.qc.ca/storage/app/media/loisirs-et-culture/patinoire-refrigeree-couverte/horaire_covered_rink_winter_2026-2027-web.pdf) · golden `tests/golden/dorval-season.json`

| Day | Sessions |
|---|---|
| Mon | 09:00–12:15 – · 12:30–14:00 Stick & Puck · 14:15–15:45 Public Skate · 16:15–17:30 Family Hockey · 17:45–19:15 Stick & Puck · 19:30–21:00 Shinny |
| Tue | 09:00–10:30 Public Skate · 10:45–12:15 Stick & Puck · 12:30–14:00 Public Skate · 14:15–15:45 Stick & Puck · 16:15–17:30 Public Skate · 17:45–19:15 Family Hockey · 19:30–21:00 Shinny |
| Wed | 09:00–10:30 Public Skate · 10:45–12:15 Stick & Puck · 12:30–14:00 – · 14:15–15:45 Public Skate · 16:15–17:30 Family Hockey · 17:45–19:15 Public Skate · 19:30–21:00 Shinny |
| Thu | 09:00–12:15 – · 12:30–14:00 Public Skate · 14:15–15:45 Stick & Puck · 16:15–17:30 Family Hockey · 17:45–19:15 Stick & Puck · 19:30–21:00 Public Skate |
| Fri | 09:00–10:30 Public Skate · 10:45–12:15 Stick & Puck · 12:30–14:00 Stick & Puck · 14:15–15:45 Public Skate · 16:15–17:30 Ringette · 17:45–19:15 Family Hockey · 19:30–21:00 Shinny |
| Sat | 09:00–10:30 Family Hockey · 10:45–12:15 Stick & Puck · 12:30–14:00 Public Skate · 14:15–15:45 Shinny · 16:15–17:30 Family Hockey · 17:45–19:15 Public Skate · 19:30–21:00 Stick & Puck |
| Sun | 09:00–10:30 Public Skate · 10:45–12:15 Family Hockey · 12:30–14:00 Stick & Puck · 14:15–15:45 Shinny · 16:15–17:30 Public Skate · 17:45–19:15 Family Hockey · 19:30–21:00 Public Skate |

## Dorval covered rink, holidays Dec 21 to Jan 3 (same template both weeks)

[PDF](https://www.ville.dorval.qc.ca/storage/app/media/loisirs-et-culture/patinoire-refrigeree-couverte/horaire_covered_rink_holiday2026-2027-web.pdf) · golden `tests/golden/dorval-holiday.json`

| Day | Sessions |
|---|---|
| Mon | 09:00–12:15 – · 12:30–14:00 Stick & Puck · 14:15–15:45 Public Skate · 16:15–17:30 Family Hockey · 17:45–19:15 Stick & Puck · 19:30–21:00 Public Skate |
| Tue | 09:00–10:30 Public Skate · 10:45–12:15 Stick & Puck · 12:30–14:00 Public Skate · 14:15–15:45 Stick & Puck · 16:15–17:30 Public Skate · 17:45–19:15 Family Hockey · 19:30–21:00 Shinny |
| Wed | 09:00–10:30 Public Skate · 10:45–12:15 Stick & Puck · 12:30–14:00 – · 14:15–15:45 Public Skate · 16:15–17:30 Family Hockey · 17:45–19:15 Public Skate · 19:30–21:00 Shinny |
| Thu | 09:00–10:30 Public Skate · 10:45–12:00 Stick & Puck · 12:30–21:00 – |
| Fri | 09:00–21:00 – |
| Sat | 09:00–12:15 – · 12:00–17:00 Public Skate · 16:15–21:00 – |
| Sun | 09:00–21:00 Public Skate |

## Bob-Birnie public skating, December 2026

[PDF](https://www.pointe-claire.ca/assets/images/Documents/1226_Horaire_EN.pdf) · golden `tests/golden/bob-birnie-monthly.json`

| Date | Sessions |
|---|---|
| Tue Dec 1 | 11:00–12:20 Public Skate |
| Wed Dec 2 | 11:00–12:20 Public Skate |
| Thu Dec 3 | 11:00–12:20 Public Skate |
| Fri Dec 4 | 09:00–10:20 Public Skate 55+ · 11:00–12:20 Public Skate · 19:00–20:20 Public Skate |
| Sat Dec 5 | 19:00–20:20 Public Skate |
| Sun Dec 6 | 13:00–14:20 Public Skate |
| Mon Dec 7 | 11:00–12:20 Public Skate |
| Tue Dec 8 | 11:00–12:20 Public Skate |
| Wed Dec 9 | 11:00–12:20 Public Skate |
| Thu Dec 10 | 11:00–12:20 Public Skate |
| Fri Dec 11 | 09:00–10:20 Public Skate 55+ · 11:00–12:20 Public Skate · 19:00–20:20 Public Skate |
| Sat Dec 12 | 19:00–20:20 Public Skate |
| Sun Dec 13 | 13:00–14:20 Public Skate |
| Mon Dec 14 | 11:00–12:20 Public Skate |
| Tue Dec 15 | 11:00–12:20 Public Skate |
| Wed Dec 16 | 11:00–12:20 Public Skate |
| Thu Dec 17 | 11:00–12:20 Public Skate |
| Fri Dec 18 | 09:00–10:20 Public Skate 55+ · 11:00–12:20 Public Skate · 19:00–20:20 Public Skate |
| Sat Dec 19 | 19:00–20:20 Public Skate |
| Sun Dec 20 | 13:00–14:20 Public Skate |
| Mon Dec 21 | 11:00–12:20 Public Skate · 14:30–15:50 Public Skate |
| Tue Dec 22 | 11:00–12:20 Public Skate · 14:30–15:50 Public Skate |
| Wed Dec 23 | 11:00–12:20 Public Skate · 14:30–15:50 Public Skate |
| Sat Dec 26 | 11:00–12:20 Public Skate |
| Sun Dec 27 | 13:00–14:20 Public Skate |
| Mon Dec 28 | 11:00–12:20 Public Skate · 14:30–15:50 Public Skate |
| Tue Dec 29 | 11:00–12:20 Public Skate · 14:30–15:50 Public Skate |
| Wed Dec 30 | 11:00–12:20 Public Skate · 14:30–15:50 Public Skate |

Not listed, as expected: Nov 29 to 30 and Jan 1 to 2 (grey, other months), Dec 24, 25 and 31 (CLOSED).

## Bob-Birnie holiday public activities, Dec 21 to Jan 2

[PDF](https://www.pointe-claire.ca/assets/images/Documents/Holiday_Public-Activities_2627_EN.pdf) · golden `tests/golden/bob-birnie-holiday.json`

| Date | Sessions |
|---|---|
| Mon Dec 21 | 08:30–09:50 Family Hockey · 13:00–14:20 Hockey 12+ · 13:00–14:20 Figure Skating |
| Tue Dec 22 | 09:30–10:50 Family Hockey · 13:00–14:20 Ringette · 13:00–14:20 Figure Skating · 14:30–15:50 Hockey 12+ |
| Wed Dec 23 | 08:00–09:20 Family Hockey · 13:00–14:20 Ringette · 14:30–15:50 Hockey 12+ |
| Sat Dec 26 | 09:30–10:50 Family Hockey · 12:30–13:50 Hockey 12+ |
| Mon Dec 28 | 09:30–10:50 Family Hockey · 13:00–14:20 Hockey 12+ · 13:00–14:20 Figure Skating |
| Tue Dec 29 | 09:30–10:50 Family Hockey · 13:00–14:20 Ringette · 13:00–14:20 Figure Skating · 14:30–15:50 Hockey 12+ |
| Wed Dec 30 | 09:30–22:50 Family Hockey · 13:00–14:20 Ringette · 14:30–15:50 Hockey 12+ |
| Sat Jan 2 | 09:30–10:50 Family Hockey · 12:30–13:50 Hockey 12+ |

The PDF prints Dec 30 Family Hockey as "9:30 AM – 10:50 PM". The reader keeps it as printed (09:30–22:50 above); the build corrects it to 10:50 AM and logs a warning.

## Beaconsfield arena, Dec 7 to 13 (next-week PDF)

Linked from the public activities schedule page · golden `tests/golden/beaconsfield-week-44.json`

| Date | Sessions |
|---|---|
| Mon Dec 7 | 10:00–10:50 Public Skate · 11:30–12:50 Adult Shinny (15+) · 13:00–14:20 Figure Skating |
| Wed Dec 9 | 06:30–07:50 Figure Skating · 11:30–12:50 Adult Shinny (15+) · 13:00–14:20 Public Skate |
| Fri Dec 11 | 07:30–08:50 Figure Skating · 10:00–10:50 Public Skate · 11:30–12:50 Shinny 35+ · 17:00–17:50 Mini Shinny (4–7) · 18:00–18:50 Junior Shinny (8–14) · 19:00–20:20 Public Skate · 20:30–21:20 Adult Shinny (15+) |
| Sun Dec 13 | 11:00–11:50 Figure Skating · 14:00–15:50 Public Skate: The Adventuring Elves |

## Beaconsfield arena, Nov 30 to Dec 6 (this-week PDF, cross-checked against the HTML table)

Linked from the public activities schedule page · golden `tests/golden/beaconsfield-week-43.json`

| Date | Sessions |
|---|---|
| Mon Nov 30 | 11:30–12:50 Adult Shinny (15+) · 13:00–14:20 Figure Skating |
| Wed Dec 2 | 06:30–07:50 Figure Skating · 11:30–12:50 Adult Shinny (15+) · 13:00–14:20 Public Skate |
| Fri Dec 4 | 07:30–08:50 Figure Skating · 11:30–12:50 Shinny 35+ · 17:00–17:50 Mini Shinny (4–7) · 18:00–18:50 Junior Shinny (8–14) · 19:00–20:20 Public Skate · 20:30–21:20 Adult Shinny (15+) |
| Sun Dec 6 | 14:00–15:50 Public Skate |
