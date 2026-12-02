# M4 on-device test: reminders, calendar, share

Run once on a real iPhone with a TestFlight or Xcode build, on a day with sessions in the feed.

1. **Permission.** Tap a bell on Now. Set "Remind me at ...". iOS asks to send notifications: allow. The bell fills.
2. **One-off.** Pick a session 30 to 60 minutes away, turn "Every <day>" off, lead "15 min". Lock the phone. The notification arrives 15 minutes before, titled "<Session> in 15 min", with the rink and times.
3. **Weekly.** On Schedule, pick a session next week, keep "Every <day>" on. Rinks, gear, Settings: "Upcoming reminders" lists every matching session in the next two weeks, at the lead time.
4. **Edit and stop.** Tap the filled bell. The sheet opens with your choices. Change the lead, save; Settings shows the new times. Tap the bell again, "Stop reminding me": the bell empties and the list drops it.
5. **Rebuilt after refresh.** Pull to refresh on Now. Settings still lists the same reminders (same times).
6. **Offline.** Airplane mode on, quit and reopen Shinny. Now shows "Offline" and the cached sessions; reminders are unchanged.
7. **Cancelled.** Hard to stage on a live feed: covered by `CancellationTests`. When the city drops a reminded session, the next refresh posts "Cancelled: <activity>".
8. **Calendar.** In the sheet, Add to Calendar. iOS asks for write access once: allow. Calendar has the event with the rink as location and the schedule URL in the notes. Repeat with access denied in Settings, Privacy, Calendars: the sheet says how to allow it.
9. **Ask the family.** In the sheet, Ask the family, then Messages. The text reads like "Family Hockey at Dorval Covered Rink, Sat 9:00. Who's in?".
10. **64.** Not stageable by hand: covered by `theCapKeepsTheNearest64`.
