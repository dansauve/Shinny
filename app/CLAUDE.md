# CLAUDE.md: app/ (Shinny iOS)

**Shinny** is a family-only iOS app (not for sale, TestFlight only) that shows West Island rink status and the next public skate, family hockey, shinny, stick & puck and ringette sessions. It reads one JSON feed built by `../feed/` and published to GitHub Pages. It never scrapes city sites itself. Read `../docs/PLAN.md` section 6 first. Mockup: https://claude.ai/artifact/ND7t1TKgt818NFdpgZk5p8

## Stack
- Swift 6, SwiftUI, iOS 26+ (Horizon's floor; the family's phones run it), `@Observable`, async/await.
- Only dependency: **Horizon**, Dan's shared design system (also used by Float, Rays and Daylight), pinned by exact version from `https://github.com/dansauve/Horizon.git` (local checkout `~/Cowork/Horizon`). Shinny is one of Horizon's family apps: Horizon's tests read this repo's code, so follow `~/Cowork/Horizon/AGENTS.md`. A new Horizon release is a pin move here (`version` in `project.pbxproj`) in a commit of its own.
- Apple frameworks: UserNotifications, EventKit (write-only access), MapKit, BackgroundTasks.

## Layout (paths relative to `app/`)
```
Shinny.xcodeproj    hand-written, synchronized folders (add files on disk, no project edits)
Config.xcconfig     identity (Shinny Dev in Debug) and SHINNY_FEED_URL
ShinnyInfo.plist    ShinnyFeedURL = $(SHINNY_FEED_URL)
Shinny/
  App/            ShinnyApp, RootTabs (Now, Schedule, Rinks, Map; gear for Settings, bell for Reminders), Settings, ShinnyTokens (the one tokens file)
  Features/
    Now/  Schedule/  RinkDetail/  Rinks/  Shared/  Map/  Reminders/
  Services/       ReminderService (local notifications), CalendarService (write-only), BackgroundRefresh (BGAppRefreshTask com.dansauve.Shinny.refresh)
  Assets.xcassets AccentColor (= ShinnyTokens.accent.foreground), and the launch screen: LaunchGlyph on LaunchBackground (= ShinnyTokens.page)
  PrivacyInfo.xcprivacy   UserDefaults (CA92.1) is the only required-reason API; PrivacyManifestTests pins it
ShinnyKit/        models, FeedClient, FeedStore, favourites, now/next, freshness (swift test)
  Tests/ShinnyKitTests/Resources/feed.live-*.json   a saved live feed
ShinnyTests/      app-level tests; docs/feed.sample.json is bundled by reference
screenshots/      simulator screenshots per milestone
```
Release: `../docs/TESTFLIGHT.md`. On-device checks for reminders: `../docs/M4-device-test.md`.
Pure logic (models, now/next, reminder rule expansion) lives in the local package `ShinnyKit`, tested with `swift test` without a simulator.

## Commands
- Logic tests: `cd ShinnyKit && swift test`
- App build and tests: `xcodebuild test -scheme Shinny -destination 'platform=iOS Simulator,name=iPhone 17,OS=26.4'` (the iPhone 16 simulators here run iOS 18 and can't run the app).
- Launch arguments: `-ShinnyDemo` reads the bundled sample at Sat Dec 12, 9:40 (the mockup's moment); `-ShinnyOffline` fails every fetch, to check the app runs from its cache.

## Rules
- **The feed is the source of truth.** Decode defensively: unknown enum values map to `.unknown` / `.other`, never crash. A new feed field must not require an app update.
- **Show freshness everywhere.** Each status shows its age; older than 24 h turns grey ("Not updated since <day>"). Facilities without published status say "No live status, check in person". A session read from a PDF shows a `PDF` badge on the Now card only, and the rink page links the original; lists leave it off, since it would sit on row after row.
- **A favourite rink is starred wherever its sessions are listed**: a small star before its name (`RinkPlace`), in the page's ink, never gold.
- **Inject time.** `FeedStore` takes a `now` provider so now / later-today logic is unit-tested with a frozen clock. Display in `America/Toronto`.
- **Reminders** are rebuilt from rules after every feed refresh. Respect iOS's 64 pending local notification limit (nearest first). Weekly rules key on facility + activity + weekday + start time, not on session IDs.
- **Horizon first.** Use Horizon colors, type, spacing and components. Gold means "now". Activity colors: public skate = sky, family hockey = coral, shinny = sea, stick & puck = seafoam, ringette = violet (`ShinnyTokens.ringette`, Shinny's own: no Horizon colour is free for it). A session can count as more than one activity (`alsoActivities`): filters match any of them, its bar stacks their colours and its tags name each. Never use color as the only signal. Use Horizon's components where one fits (Schedule's days are `DayWeeks`, one week, under `DayListHeader` and `DayStepper`). What only Shinny draws stays here, built on Horizon tokens, one shared copy each: `FilterChipRow` and `StatusPill` in `Features/Shared`, their styles in `ShinnyTokens.swift`. Shinny is family-only, so a one-app piece doesn't go into Horizon.
- **Accessibility.** Every icon-only button has an accessibility label; touch targets at least 44 pt; Dynamic Type must not clip the Now card or session rows.
- "Shinny" is both the app name and an activity (`Activity.shinny`, chip label "Shinny"). Keep the activity name as is; use the module or type prefix to disambiguate in code.
- No analytics, no accounts, no third-party SDKs.
- **Closest to home goes by road.** `FeedStore.measureDrives()` asks `AppleMapsRouter` (MapKit ETA) for the drive to the 20 places nearest Home in a straight line, keeps the answers on the phone per Home (`DriveStore`), and sorts by them. A car glyph marks a distance by road; without it, it is a straight line (not measured yet, or offline). Drives leave at the next 3 a.m. (`MapLogic.quietDeparture`): the ETA's distance is the fastest route's for its departure, and asked for now, a jam can swap a 4.5 km drive for a 10 km highway loop.
- **The launch screen is the icon's artwork on the page**, like Float's and Daylight's: `UILaunchScreen` in `ShinnyInfo.plist`, no storyboard. `LaunchGlyph` is `AppIcon.icon` without its tile (no grain, glass or shadow), 148 pt square at 1x/2x/3x, light and dark, drawn by Horizon's renderer as Float's and Daylight's are. When the icon changes, redraw it from `~/Cowork/Horizon` with `swift Tools/render-launch-glyphs.swift Shinny` and commit the image set. `LaunchScreenTests` holds the ground to `ShinnyTokens.page` and the accent to `ShinnyTokens.accent`. A simulator that has launched Shinny before can keep its old launch snapshot: check on a fresh one.
- **A new required-reason API** (a file's date, free disk space, boot time) changes `PrivacyInfo.xcprivacy` and `PrivacyManifestTests` in the same commit.
- Minimize em dashes in UI copy and docs.

## Done means
Tests pass, the screen matches the mockup (or the commit explains the difference), and the commit lists what was checked in the simulator or on device.
