# TestFlight: the "Family" group

Shinny ships only through TestFlight, to an external group called **Family**. Never submit it for App Store release.

## Once: App Store Connect
1. **Bundle ID.** developer.apple.com, Certificates, Identifiers & Profiles, Identifiers, +, App IDs: `com.dansauve.Shinny`, explicit. Capabilities: **iCloud** (key-value storage only; it carries personal stars) and **Background Modes** isn't listed there (it's in Info.plist, nothing to tick). Push Notifications: not needed (reminders are local).
2. **App record.** App Store Connect, Apps, +, New App: platform iOS, name "Shinny" (if taken, "Shinny Rinks" and keep the display name Shinny), language English (Canada), bundle ID `com.dansauve.Shinny`, SKU `shinny`, access Full.
3. **App Privacy.** App Store Connect, the app, App Privacy: "Data Not Collected". (No analytics, no accounts; the feed is fetched anonymously from GitHub Pages; reminders and Home stay on the phone; stars sync through the person's own iCloud.) The app's `PrivacyInfo.xcprivacy` matches: no tracking, no data collected, and UserDefaults (CA92.1) as the only required-reason API (`PrivacyManifestTests` holds it to that).
4. **Export compliance.** Already answered in the build (`ITSAppUsesNonExemptEncryption = NO`), so builds skip the question.

## Each build
5. In `app/Config.xcconfig`, bump `CURRENT_PROJECT_VERSION` (and `MARKETING_VERSION` for a new feature release).
6. Xcode, scheme Shinny, destination "Any iOS Device (arm64)", Product, Archive. Release uses `com.dansauve.Shinny` and the AppIcon (Debug is Shinny Dev with the construction-tape icon).
7. Organizer, Distribute App, App Store Connect, Upload. Automatic signing with team CB23B5L236.
8. Wait for processing (10 to 30 minutes; an email arrives).

## Once: the Family group
9. App Store Connect, the app, TestFlight, External Testing, +, group name **Family**. Turn off "Enable public link" (family only).
10. Add the processed build to Family. Fill **Test Information** once: beta description ("Is the rink open, and when's the next public skate, family hockey, shinny or stick & puck in the West Island"), feedback email, and a note for Beta App Review: "Family app, no login. It reads a public JSON feed of municipal rink schedules. To try it: open Now; tap a bell to set a reminder; Map, house button, to set Home."
11. Submit for **Beta App Review** (first build of a group only; usually under a day).
12. Testers: add each family member by name and Apple ID email under Family, Testers. They get an email; they install the **TestFlight** app, open the invite, Install.

## Afterwards
13. **Builds expire after 90 days.** Put a calendar reminder 80 days after each upload; plan a mid-season rebuild (late January for a December build).
14. New builds to Family need no new review unless the change is big; testers update from TestFlight (turn on Automatic Updates in TestFlight's settings).
15. On each phone, the first run asks for notifications when the first reminder is set, and for calendar access the first time "Add to Calendar" is used. Nothing else asks.

## Before the first upload, check
- [ ] App icon looks right in light, dark and tinted (Settings, Home Screen, Customize). Horizon renders it in `Horizon/docs/icons/shinny-*.png`.
- [ ] Launch screen looks right on the phone in light and dark: the icon's artwork on the page's ice, then Now with no flash. Judge its colours on a device; the Simulator oversaturates launch snapshots.
- [ ] `docs/M4-device-test.md` passes on one real phone.
- [ ] Background refresh: in Xcode, run on device, pause, `e -l objc -- (void)[[BGTaskScheduler sharedScheduler] _simulateLaunchForTaskWithIdentifier:@"com.dansauve.Shinny.refresh"]`, resume: the feed's "Updated" time changes.
- [ ] family.favourites in `feed/config/family.yaml` lists the rinks you want on every phone.
