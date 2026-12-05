import Foundation
import Testing
@testable import ShinnyKit

@Suite struct ReminderExpansionTests {
    let kirkland = "kirkland-arena"

    func s(_ id: String, _ start: String, _ end: String, facility: String = "dorval-covered-rink",
           activity: Activity = .familyHockey, title: String? = nil) -> Session {
        var x = session(id, start, end, facility: facility, activity: activity)
        if let title { x.title = title }
        return x
    }

    @Test func weeklyMatchesFacilityActivityWeekdayAndTime() {
        let sat = s("a", "2026-12-12 09:00", "2026-12-12 10:00")
        let rule = ReminderRule(kind: .weekly(WeeklySlot(sat)), lead: .min30)
        let sessions = [
            sat,
            s("b", "2026-12-19 09:00", "2026-12-19 10:00"),                       // next Saturday
            s("c", "2026-12-19 09:30", "2026-12-19 10:30"),                       // other time
            s("d", "2026-12-20 09:00", "2026-12-20 10:00"),                       // Sunday
            s("e", "2026-12-19 09:00", "2026-12-19 10:00", facility: kirkland),   // other rink
            s("f", "2026-12-19 09:00", "2026-12-19 10:00", activity: .publicSkate), // other activity
        ]
        let plan = ReminderPlanner.plan(rules: [rule], sessions: sessions, now: toronto("2026-12-10 12:00"))
        #expect(plan.map(\.session.sessionId) == ["a", "b"])
        #expect(plan[0].fireDate == toronto("2026-12-12 08:30"))
        #expect(plan[0].title == "Family hockey in 30 min")
        #expect(rule.id == "weekly|dorval-covered-rink|family_hockey|7|9:0")  // the slot, not the session id
    }

    /// Ringette used to be filed as "other": reminders saved on it then still find it, and
    /// a reminder made now on ringette doesn't take other activities.
    @Test func remindersSavedOnOtherFindRingette() {
        let old = s("old-id", "2026-12-11 16:15", "2026-12-11 17:30", activity: .other, title: "Ringette")
        let now = s("new-id", "2026-12-11 16:15", "2026-12-11 17:30", activity: .ringette, title: "Ringette")
        let next = s("next", "2026-12-18 16:15", "2026-12-18 17:30", activity: .ringette, title: "Ringette")
        let weekly = ReminderRule(kind: .weekly(WeeklySlot(old)), lead: .min30)
        let once = ReminderRule(kind: .once(SessionRef(old)), lead: .min30)
        let at = toronto("2026-12-10 12:00")
        #expect(ReminderPlanner.plan(rules: [weekly], sessions: [now, next], now: at).map(\.session.sessionId) == ["new-id", "next"])
        #expect(ReminderPlanner.plan(rules: [once], sessions: [now, next], now: at).map(\.session.sessionId) == ["new-id"])
        #expect(SessionRef(old).find(in: [now]) == now)
        let figure = s("fig", "2026-12-18 16:15", "2026-12-18 17:30", activity: .other, title: "Figure Skating")
        let ringetteRule = ReminderRule(kind: .weekly(WeeklySlot(now)), lead: .min30)
        #expect(ReminderPlanner.plan(rules: [ringetteRule], sessions: [figure], now: at).isEmpty)
    }

    /// Mar 14 2027: clocks spring forward. A Saturday 9:00 rule stays 9:00 local on both sides.
    @Test func weeklyAcrossDST() {
        let before = s("x", "2027-03-13 09:00", "2027-03-13 10:00")
        let after = s("y", "2027-03-20 09:00", "2027-03-20 10:00")
        let sunday = s("z", "2027-03-14 09:00", "2027-03-14 10:00")
        let rules = [ReminderRule(kind: .weekly(WeeklySlot(before)), lead: .min30),
                     ReminderRule(kind: .weekly(WeeklySlot(sunday)), lead: .atStart)]
        let plan = ReminderPlanner.plan(rules: rules, sessions: [before, sunday, after], now: toronto("2027-03-12 12:00"))
        #expect(plan.map(\.session.sessionId) == ["x", "z", "y"])
        #expect(plan[0].fireDate == toronto("2027-03-13 08:30"))
        #expect(plan[1].fireDate == toronto("2027-03-14 09:00"))
        #expect(plan[2].fireDate == toronto("2027-03-20 08:30"))
        #expect(plan[2].fireDate.timeIntervalSince(plan[0].fireDate) == 7 * 24 * 3600 - 3600)
        #expect(WeeklySlot(after) == WeeklySlot(before))
    }

    /// Dorval's holiday schedule (Dec 21 to Jan 3) replaces the season grid in the feed: the
    /// Saturday 9:00 slot disappears for two weeks and family hockey moves to noon.
    @Test func dorvalHolidayOverride() {
        let season = ["2026-12-19", "2027-01-09"].enumerated().map { i, d in s("season\(i)", "\(d) 09:00", "\(d) 10:00") }
        let holiday = ["2026-12-26", "2027-01-02"].enumerated().map { i, d in s("holiday\(i)", "\(d) 12:00", "\(d) 13:00") }
        let sessions = season + holiday
        let nineOClock = ReminderRule(kind: .weekly(WeeklySlot(season[0])), lead: .min15)
        let noon = ReminderRule(kind: .weekly(WeeklySlot(holiday[0])), lead: .min15)
        let now = toronto("2026-12-18 12:00")
        #expect(ReminderPlanner.plan(rules: [nineOClock], sessions: sessions, now: now).map(\.session.sessionId) == ["season0"])
        #expect(ReminderPlanner.plan(rules: [noon], sessions: sessions, now: now).map(\.session.sessionId) == ["holiday0", "holiday1"])
        // On Jan 2 the season comes back in range.
        let later = ReminderPlanner.plan(rules: [nineOClock], sessions: sessions, now: toronto("2027-01-02 13:30"))
        #expect(later.map(\.session.sessionId) == ["season1"])
    }

    @Test func pastFireDatesAndInProgressSessionsAreSkipped() {
        let x = s("a", "2026-12-12 10:30", "2026-12-12 11:50")
        let rule = ReminderRule(kind: .once(SessionRef(x)), lead: .hour1)
        #expect(ReminderPlanner.plan(rules: [rule], sessions: [x], now: toronto("2026-12-12 09:45")).isEmpty)
        #expect(ReminderPlanner.plan(rules: [rule], sessions: [x], now: toronto("2026-12-12 09:15")).count == 1)
        #expect(ReminderPlanner.plan(rules: [rule], sessions: [x], now: toronto("2026-12-12 11:00")).isEmpty)
    }

    @Test func oneSessionTwoRulesOneReminderTheEarliest() {
        let x = s("a", "2026-12-12 10:30", "2026-12-12 11:50")
        let rules = [ReminderRule(kind: .once(SessionRef(x)), lead: .min15, notifyIfCancelled: false),
                     ReminderRule(kind: .weekly(WeeklySlot(x)), lead: .hour1, notifyIfCancelled: true)]
        let plan = ReminderPlanner.plan(rules: rules, sessions: [x], now: toronto("2026-12-12 08:00"))
        #expect(plan.count == 1)
        #expect(plan[0].fireDate == toronto("2026-12-12 09:30"))
        #expect(plan[0].notifyIfCancelled)
    }

    @Test func theCapKeepsTheNearest64() {
        let start = toronto("2026-12-12 07:00")
        let sessions = (0..<100).map { i -> Session in
            let st = start.addingTimeInterval(Double(i) * 3 * 3600)
            return Session(id: "s\(i)", facilityId: "f\(i % 3)", activity: .publicSkate, title: "Public Skate",
                           start: st, end: st.addingTimeInterval(3600))
        }
        let rules = (0..<100).map { ReminderRule(kind: .once(SessionRef(sessions[$0])), lead: .atStart) }
        let plan = ReminderPlanner.plan(rules: rules, sessions: sessions, now: toronto("2026-12-12 06:00"))
        #expect(plan.count == 64)
        #expect(plan.map(\.session.sessionId) == (0..<64).map { "s\($0)" })
        #expect(zip(plan, plan.dropFirst()).allSatisfy { $0.fireDate < $1.fireDate })
    }

    @Test func nothingBeyondTheFeedsTwoWeeks() {
        let far = s("far", "2027-01-30 09:00", "2027-01-30 10:00")
        let rule = ReminderRule(kind: .weekly(WeeklySlot(far)))
        #expect(ReminderPlanner.plan(rules: [rule], sessions: [far], now: toronto("2026-12-12 09:00")).isEmpty)
    }
}

@Suite struct CancellationTests {
    let now = toronto("2026-12-12 08:00")

    func planned(_ x: Session, cancel: Bool = true) -> [PlannedReminder] {
        ReminderPlanner.plan(rules: [ReminderRule(kind: .once(SessionRef(x)), lead: .min15, notifyIfCancelled: cancel)],
                             sessions: [x], now: now)
    }

    @Test func aVanishedSessionIsCancelled() {
        let x = session("a", "2026-12-12 10:30", "2026-12-12 11:50", facility: "kirkland-arena", activity: .familyHockey)
        let facility = Facility(id: "kirkland-arena", name: "Kirkland Arena", city: "kirkland", kind: .arena)
        let gone = ReminderPlanner.cancellations(previous: planned(x), sessions: [], facilities: [facility], now: now)
        #expect(gone.count == 1)
        #expect(gone[0].title == "Cancelled: Family hockey")
        #expect(gone[0].body.hasPrefix("Kirkland Arena, Sat 10:30 AM"))
    }

    @Test func aRenamedSessionInTheSameSlotIsNotCancelled() {
        let x = session("a", "2026-12-12 10:30", "2026-12-12 11:50")
        var renamed = x
        renamed.id = "b"
        renamed.title = "Family Hockey (U12)"
        #expect(ReminderPlanner.cancellations(previous: planned(x), sessions: [renamed], now: now).isEmpty)
        // and the rule still finds it
        let rule = ReminderRule(kind: .once(SessionRef(x)))
        #expect(rule.covers(renamed))
    }

    @Test func pastOccurrencesAndRulesWithoutTheToggleAreIgnored() {
        let x = session("a", "2026-12-12 10:30", "2026-12-12 11:50")
        #expect(ReminderPlanner.cancellations(previous: planned(x), sessions: [], now: toronto("2026-12-12 11:00")).isEmpty)
        #expect(ReminderPlanner.cancellations(previous: planned(x, cancel: false), sessions: [], now: now).isEmpty)
    }

    @Test func aRinkWithStaleStatusIsNotCalledCancelledYet() {
        // Holleuffer's sessions are published only while its status is open; when Kirkland's
        // page is blocked the status goes stale and the sessions drop out with it.
        let x = session("a", "2026-12-12 18:00", "2026-12-12 19:00", facility: "kirkland-holleuffer-park")
        let stale = [FacilityStatus(facilityId: "kirkland-holleuffer-park", state: .open, stale: true)]
        #expect(ReminderPlanner.cancellations(previous: planned(x), sessions: [], status: stale, now: now).isEmpty)
        #expect(ReminderPlanner.unconfirmed(previous: planned(x), sessions: [], status: stale, now: now)
            .map(\.session.sessionId) == ["a"])
        let fresh = [FacilityStatus(facilityId: "kirkland-holleuffer-park", state: .closed)]
        #expect(ReminderPlanner.cancellations(previous: planned(x), sessions: [], status: fresh, now: now).count == 1)
        #expect(ReminderPlanner.unconfirmed(previous: planned(x), sessions: [], status: fresh, now: now).isEmpty)
    }

    @Test func aWeeklyOccurrenceDroppedByTheFeedIsCancelled() {
        let a = session("a", "2026-12-12 10:30", "2026-12-12 11:50")
        let b = session("b", "2026-12-19 10:30", "2026-12-19 11:50")
        let previous = ReminderPlanner.plan(rules: [ReminderRule(kind: .weekly(WeeklySlot(a)))], sessions: [a, b], now: now)
        let gone = ReminderPlanner.cancellations(previous: previous, sessions: [a], now: now)
        #expect(gone.map(\.session.sessionId) == ["b"])
    }
}

@Suite @MainActor struct ReminderStoreTests {
    @Test func rulesPersistAndTheStoreRebuildsOnChange() throws {
        let kv = MemoryKeyValueStore()
        let feed = try Fixtures.sample()
        let store = FeedStore(client: nil, store: MemoryKeyValueStore(), localStore: kv, feed: feed,
                              now: Frozen(date: toronto("2026-12-12 08:00")).now)
        var rebuilds = 0
        store.onRemindersNeedRebuild = { rebuilds += 1 }
        let hockey = try #require(feed.sessions.first { $0.id == "a77e02" })
        store.setReminder(for: hockey, lead: .min30, weekly: true, notifyIfCancelled: true)
        #expect(rebuilds == 1)
        #expect(store.isReminded(hockey))
        #expect(store.plannedReminders().first?.fireDate == toronto("2026-12-12 10:00"))
        let again = FeedStore(client: nil, store: MemoryKeyValueStore(), localStore: kv, feed: feed,
                              now: Frozen(date: toronto("2026-12-12 08:00")).now)
        #expect(again.rules == store.rules)
        // First rebuild records; a feed without the session then reports it cancelled.
        _ = again.takeCancellationsAndRecord(again.plannedReminders())
        var after = feed
        after.sessions.removeAll { $0.id == "a77e02" }
        again.replaceFeed(after)
        #expect(again.takeCancellationsAndRecord(again.plannedReminders()).map(\.session.sessionId) == ["a77e02"])
        store.removeReminder(for: hockey)
        #expect(!store.isReminded(hockey))
    }

    @Test func aCancellationWaitsForItsRinksStatus() {
        let rink = "kirkland-holleuffer-park"
        let x = session("h1", "2026-12-12 18:00", "2026-12-12 19:00", facility: rink)
        let feed = Feed(generatedAt: toronto("2026-12-12 07:47"),
                        status: [FacilityStatus(facilityId: rink, state: .open)], sessions: [x])
        let store = FeedStore(client: nil, store: MemoryKeyValueStore(), localStore: MemoryKeyValueStore(), feed: feed,
                              now: Frozen(date: toronto("2026-12-12 08:00")).now)
        store.setReminder(for: x, lead: .min30, weekly: false, notifyIfCancelled: true)
        _ = store.takeCancellationsAndRecord(store.plannedReminders())

        // Kirkland's page is blocked: the status is stale and the sessions are gone. Not yet.
        var blocked = feed
        blocked.status = [FacilityStatus(facilityId: rink, state: .open, stale: true)]
        blocked.sessions = []
        store.replaceFeed(blocked)
        #expect(store.takeCancellationsAndRecord(store.plannedReminders()).isEmpty)
        #expect(store.takeCancellationsAndRecord(store.plannedReminders()).isEmpty)

        // The page answers again, the rink is closed: cancelled, and said once.
        var closed = feed
        closed.status = [FacilityStatus(facilityId: rink, state: .closed)]
        closed.sessions = []
        store.replaceFeed(closed)
        #expect(store.takeCancellationsAndRecord(store.plannedReminders()).map(\.session.sessionId) == ["h1"])
        #expect(store.takeCancellationsAndRecord(store.plannedReminders()).isEmpty)
    }

    @Test func aBlockedRinkThatComesBackOpenIsNotCancelled() {
        let rink = "kirkland-holleuffer-park"
        let x = session("h1", "2026-12-12 18:00", "2026-12-12 19:00", facility: rink)
        let feed = Feed(generatedAt: toronto("2026-12-12 07:47"),
                        status: [FacilityStatus(facilityId: rink, state: .open)], sessions: [x])
        let store = FeedStore(client: nil, store: MemoryKeyValueStore(), localStore: MemoryKeyValueStore(), feed: feed,
                              now: Frozen(date: toronto("2026-12-12 08:00")).now)
        store.setReminder(for: x, lead: .min30, weekly: false, notifyIfCancelled: true)
        _ = store.takeCancellationsAndRecord(store.plannedReminders())
        var blocked = feed
        blocked.status = [FacilityStatus(facilityId: rink, state: .open, stale: true)]
        blocked.sessions = []
        store.replaceFeed(blocked)
        #expect(store.takeCancellationsAndRecord(store.plannedReminders()).isEmpty)
        store.replaceFeed(feed)
        #expect(store.takeCancellationsAndRecord(store.plannedReminders()).isEmpty)
        #expect(store.plannedReminders().map(\.session.sessionId) == ["h1"])
    }

    @Test func aRemovedReminderIsNeverCalledCancelled() {
        let x = session("a", "2026-12-12 10:30", "2026-12-12 11:50")
        let feed = Feed(generatedAt: toronto("2026-12-12 07:47"), sessions: [x])
        let store = FeedStore(client: nil, store: MemoryKeyValueStore(), localStore: MemoryKeyValueStore(), feed: feed,
                              now: Frozen(date: toronto("2026-12-12 08:00")).now)
        store.setReminder(for: x, lead: .min15, weekly: false, notifyIfCancelled: true)
        _ = store.takeCancellationsAndRecord(store.plannedReminders())
        store.removeReminder(for: x)
        var after = feed
        after.sessions = []
        store.replaceFeed(after)
        #expect(store.takeCancellationsAndRecord(store.plannedReminders()).isEmpty)
    }

    @Test func shareText() throws {
        let feed = try Fixtures.sample()
        let s = try #require(feed.sessions.first { $0.id == "3f1c9a" })
        #expect(ShareText.make(s, facility: feed.facilities.first { $0.id == s.facilityId })
                == "Public Skate at Dorval Covered Rink, Sat 9:00. Who's in?")
    }
}
