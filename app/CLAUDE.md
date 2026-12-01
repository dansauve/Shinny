# CLAUDE.md: app/ (Shinny iOS)

**Shinny** is a family-only iOS app (not for sale, TestFlight only) that shows West Island rink status and the next public skate, family hockey, shinny and stick & puck sessions. It reads one JSON feed built by `../feed/` and published to GitHub Pages. It never scrapes city sites itself. Read `../docs/PLAN.md` section 6 first. Mockup: https://claude.ai/artifact/ND7t1TKgt818NFdpgZk5p8

## Stack
- Swift 6, SwiftUI, iOS 17+, `@Observable`, async/await.
- Only dependency: **Horizon**, Dan's shared design system package (also used by Float, Rays and Daybreak). Ask Dan for its local path or git URL if it isn't already referenced.
- Apple frameworks: UserNotifications, EventKit (write-only access), MapKit, BackgroundTasks.

## Layout (paths relative to `app/`)
```
Shinny.xcodeproj
Shinny/
  App/            ShinnyApp, root TabView (Now, Schedule, Map, Rinks), Settings
  Feed/           FeedClient, Codable models mirroring feed.v1, FeedStore (@Observable)
  Features/
    Now/  Schedule/  RinkDetail/  Rinks/  Map/  Reminders/
  Services/       ReminderService, CalendarService, Favourites, BackgroundRefresh
  Config.xcconfig SHINNY_FEED_URL
ShinnyTests/
  TestData/feed.sample.json   symlink or copy of ../docs/feed.sample.json
```
Put pure logic (models, now/next, reminder rule expansion) in a local Swift package `ShinnyKit` under `app/ShinnyKit/` so it can be tested with `swift test` without a simulator.

## Commands
- Logic tests: `cd ShinnyKit && swift test`
- App build and tests: `xcodebuild test -scheme Shinny -destination 'platform=iOS Simulator,name=iPhone 16'`

## Rules
- **The feed is the source of truth.** Decode defensively: unknown enum values map to `.unknown` / `.other`, never crash. A new feed field must not require an app update.
- **Show freshness everywhere.** Each status shows its age; older than 24 h turns grey ("Not updated since <day>"). Facilities without published status say "No live status, check in person". Sessions read from PDFs show a `PDF` badge and link to the original.
- **Inject time.** `FeedStore` takes a `now` provider so now / later-today logic is unit-tested with a frozen clock. Display in `America/Toronto`.
- **Reminders** are rebuilt from rules after every feed refresh. Respect iOS's 64 pending local notification limit (nearest first). Weekly rules key on facility + activity + weekday + start time, not on session IDs.
- **Horizon first.** Use Horizon colors, type, spacing and components. Gold means "now". Activity colors: public skate = sky, family hockey = coral, shinny = sea, stick & puck = seafoam. Never use color as the only signal. If a new component is reusable (chip row, status pill, day strip), add it to Horizon right away instead of keeping it in this app.
- **Accessibility.** Every icon-only button has an accessibility label; touch targets at least 44 pt; Dynamic Type must not clip the Now card or session rows.
- "Shinny" is both the app name and an activity (`Activity.shinny`, chip label "Shinny"). Keep the activity name as is; use the module or type prefix to disambiguate in code.
- No analytics, no accounts, no third-party SDKs.
- Minimize em dashes in UI copy and docs.

## Done means
Tests pass, the screen matches the mockup (or the commit explains the difference), and the commit lists what was checked in the simulator or on device.
