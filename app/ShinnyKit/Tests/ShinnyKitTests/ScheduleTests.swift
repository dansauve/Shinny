import Foundation
import Testing
@testable import ShinnyKit

@Suite struct NowNextTests {
    let day = [
        session("a", "2026-12-12 09:00", "2026-12-12 11:00"),
        session("b", "2026-12-12 10:30", "2026-12-12 11:50", facility: "kirkland-arena", activity: .familyHockey),
        session("c", "2026-12-12 13:00", "2026-12-12 14:20", facility: "bob-birnie-arena"),
        session("d", "2026-12-12 22:30", "2026-12-12 23:30"),
        session("e", "2026-12-13 09:00", "2026-12-13 10:20"),
    ]

    @Test func aSessionInProgressIsTheHero() {
        let now = toronto("2026-12-12 09:40")
        #expect(ScheduleLogic.hero(day, now: now)?.id == "a")
        #expect(ScheduleLogic.inProgress(day, now: now).map(\.id) == ["a"])
        #expect(ScheduleLogic.laterToday(day, now: now).map(\.id) == ["b", "c", "d"])
        #expect(abs(day[0].progress(at: now) - 1.0 / 3.0) < 0.001)
    }

    @Test func theStartIsInsideAndTheEndIsNot() {
        #expect(day[0].isInProgress(at: toronto("2026-12-12 09:00")))
        #expect(!day[0].isInProgress(at: toronto("2026-12-12 11:00")))
    }

    @Test func betweenSessionsTheNextOneIsTheHero() {
        let now = toronto("2026-12-12 12:00")
        #expect(ScheduleLogic.hero(day, now: now)?.id == "c")
        #expect(Format.until(day[2].start, now: now) == "in 1 h")
    }

    @Test func favouritesWinATieOnNow() {
        let tie = [session("x", "2026-12-12 09:00", "2026-12-12 10:00", facility: "a-rink"),
                   session("y", "2026-12-12 09:00", "2026-12-12 10:00", facility: "z-rink")]
        #expect(ScheduleLogic.hero(tie, now: toronto("2026-12-12 09:10"), favourites: ["z-rink"])?.id == "y")
    }

    /// Fri Dec 4, 7:35 PM in the live feed: two favourites and two others on at once.
    @Test func whatsOnNowIsRankedByUsefulness() {
        let on = [
            session("bea", "2026-12-04 19:00", "2026-12-04 20:20", facility: "beaconsfield-arena"),
            session("bob", "2026-12-04 19:00", "2026-12-04 20:20", facility: "bob-birnie-arena"),
            session("hol", "2026-12-04 19:15", "2026-12-04 21:30", facility: "kirkland-holleuffer-park"),
            session("dor", "2026-12-04 19:30", "2026-12-04 21:00", activity: .shinny),
            session("end", "2026-12-04 18:00", "2026-12-04 19:50", facility: "kirkland-arena"),
        ]
        let favourites: Set = ["dorval-covered-rink", "beaconsfield-arena", "kirkland-arena"]
        let now = toronto("2026-12-04 19:35")
        // Favourites with time to go, most time left first; then the others; a favourite with
        // 15 minutes left after everything worth going to.
        #expect(ScheduleLogic.onNow(on, now: now, favourites: favourites).map(\.id) == ["dor", "bea", "hol", "bob", "end"])
        #expect(ScheduleLogic.hero(on, now: now, favourites: favourites)?.id == "dor")
        // Nothing worth going to: the nearly-over session is still the card, not tomorrow's.
        let late = [session("x", "2026-12-04 21:00", "2026-12-04 22:00")]
        #expect(ScheduleLogic.hero(late, now: toronto("2026-12-04 21:50"))?.id == "x")
    }

    @Test func after23LaterTodayIsOverAndTheHeroIsTomorrow() {
        let now = toronto("2026-12-12 23:05")
        #expect(ScheduleLogic.laterToday(day, now: now).isEmpty)
        // "d" is still on until 23:30, so it's the hero.
        #expect(ScheduleLogic.hero(day, now: now)?.id == "d")
        let withoutD = day.filter { $0.id != "d" }
        #expect(ScheduleLogic.hero(withoutD, now: now)?.id == "e")
    }

    /// At 11:30 "a" (to 11:00) is over and folds away; "b" started before it ended but is still
    /// on to 11:50, so it stays with what's to come. At its last minute it's still on; at its end
    /// it's over, as its row dims.
    @Test func whatsOverFoldsAndWhatsOnStays() {
        let today = ScheduleLogic.sessions(day, on: Day(toronto("2026-12-12 12:00")))
        let split = ScheduleLogic.foldOver(today, now: toronto("2026-12-12 11:30"))
        #expect(split.over.map(\.id) == ["a"])
        #expect(split.rest.map(\.id) == ["b", "c", "d"])
        #expect(ScheduleLogic.foldOver(today, now: toronto("2026-12-12 11:49")).over.map(\.id) == ["a"])
        #expect(ScheduleLogic.foldOver(today, now: toronto("2026-12-12 11:50")).over.map(\.id) == ["a", "b"])
        // Morning: nothing over. Late at night: all of it, nothing left.
        #expect(ScheduleLogic.foldOver(today, now: toronto("2026-12-12 08:00")).over.isEmpty)
        let night = ScheduleLogic.foldOver(today, now: toronto("2026-12-12 23:45"))
        #expect(night.over.count == 4 && night.rest.isEmpty)
    }

    @Test func at2259LaterTodayStillCounts() {
        let late = [session("l", "2026-12-12 23:15", "2026-12-12 23:45")]
        #expect(ScheduleLogic.laterToday(late, now: toronto("2026-12-12 22:59")).map(\.id) == ["l"])
        #expect(ScheduleLogic.laterToday(late, now: toronto("2026-12-12 23:00")).isEmpty)
        #expect(ScheduleLogic.hero(late, now: toronto("2026-12-12 23:00")) == nil)
    }

    @Test func nothingLeftTodayMeansTomorrow() {
        let now = toronto("2026-12-12 15:00")
        let rest = day.filter { $0.id != "d" }
        #expect(ScheduleLogic.laterToday(rest, now: now).isEmpty)
        #expect(ScheduleLogic.hero(rest, now: now)?.id == "e")
    }

    @Test func dayRunsInTimeOrder() {
        let all = ScheduleLogic.sessions(Array(day.reversed()), on: Day(year: 2026, month: 12, day: 12))
        #expect(all.map(\.id) == ScheduleLogic.sessions(day, on: Day(year: 2026, month: 12, day: 12)).map(\.id))
        #expect(all.map(\.start) == all.map(\.start).sorted())
        let family = ScheduleLogic.sessions(day, on: Day(year: 2026, month: 12, day: 12), activities: [.familyHockey])
        #expect(family.map(\.id) == ["b"])
    }
}

@Suite struct CalendarEdgeTests {
    /// Mar 14 2027: clocks jump from 2:00 to 3:00 in Toronto. The day is 23 hours long.
    @Test func springForward() {
        let day = Day(year: 2027, month: 3, day: 14)
        #expect(day.end.timeIntervalSince(day.start) == 23 * 3600)
        let sessions = [
            session("before", "2027-03-14 01:00", "2027-03-14 01:50"),
            session("morning", "2027-03-14 09:00", "2027-03-14 10:00"),
            session("evening", "2027-03-14 19:00", "2027-03-14 20:00"),
            session("monday", "2027-03-15 09:00", "2027-03-15 10:00"),
        ]
        #expect(ScheduleLogic.sessions(sessions, on: day).map(\.id) == ["before", "morning", "evening"])
        // 1:30 EST is 6:30 UTC; 9:00 EDT is 13:00 UTC: 6.5 hours, not 7.5.
        let now = toronto("2027-03-14 01:30")
        #expect(ScheduleLogic.laterToday(sessions, now: now).map(\.id) == ["morning", "evening"])
        #expect(Format.until(sessions[1].start, now: now) == "in 6 h 30")
        #expect(Format.clock(sessions[1].start) == "9:00")
        // The session's 9:00 is 13:00 UTC once daylight time starts.
        #expect(sessions[1].start == FeedDecoding.parseDate("2027-03-14T09:00:00-04:00"))
    }

    @Test func newYearsEveRollsIntoJanuary() {
        let sessions = [
            session("eve", "2026-12-31 19:00", "2026-12-31 20:30"),
            session("jan1", "2027-01-01 13:00", "2027-01-01 14:20"),
        ]
        let now = toronto("2026-12-31 21:00")
        #expect(ScheduleLogic.laterToday(sessions, now: now).isEmpty)
        #expect(ScheduleLogic.hero(sessions, now: now)?.id == "jan1")
        let days = ScheduleLogic.days(from: now)
        #expect(days.first == Day(year: 2026, month: 12, day: 31))
        #expect(days[1] == Day(year: 2027, month: 1, day: 1))
        #expect(days.last == Day(year: 2027, month: 1, day: 6))
        #expect(ScheduleLogic.sessions(sessions, on: days[1]).map(\.id) == ["jan1"])
        // A notice running Dec 21 to Jan 3 covers both sides of the year.
        let holiday = Notice(facilityId: "dorval-covered-rink", text: "Holiday",
                             from: Day(year: 2026, month: 12, day: 21), to: Day(year: 2027, month: 1, day: 3))
        #expect(holiday.overlaps(days[0], days[0]))
        #expect(holiday.overlaps(days[1], days[1]))
        #expect(!holiday.overlaps(days[4], days[6]))
    }

    @Test func theScheduleHeaderNamesTheDay() {
        let today = Day(year: 2026, month: 12, day: 12)
        #expect(Format.dayName(today, today: today) == "Today")
        #expect(Format.dayName(today.adding(days: 1), today: today) == "Tomorrow")
        #expect(Format.dayName(today.adding(days: -1), today: today) == "Yesterday")
        #expect(Format.dayName(today.adding(days: 3), today: today) == "In 3 days")
        #expect(Format.dayName(today.adding(days: -4), today: today) == "4 days ago")
        // Across the clock change, still whole days.
        let march = Day(year: 2027, month: 3, day: 13)
        #expect(Format.dayName(march.adding(days: 2), today: march) == "In 2 days")
        #expect(Format.headerDate(today, isToday: true) == "Saturday, December 12")
        #expect(Format.headerDate(today.adding(days: 3), isToday: false) == "Tue, Dec 15")
    }

    @Test func theFeedsLastDayIsItsLastSession() {
        let sessions = [
            session("a", "2026-12-12 09:00", "2026-12-12 10:00"),
            session("b", "2026-12-24 22:30", "2026-12-24 23:30"),
        ]
        #expect(ScheduleLogic.lastDay(sessions) == Day(year: 2026, month: 12, day: 24))
        #expect(ScheduleLogic.lastDay([]) == nil)
    }

    @Test func theDayIsTorontosWhereverThePhoneIs() {
        // 02:00 UTC on Dec 13 is still Dec 12 in Toronto.
        let date = FeedDecoding.parseDate("2026-12-13T02:00:00Z")!
        #expect(Day(date) == Day(year: 2026, month: 12, day: 12))
    }
}

@Suite @MainActor struct PostedTests {
    let now = toronto("2026-12-12 09:40")

    @Test func aSourcesDatesSayHowFarARinkHasPosted() {
        func s(_ id: String, _ start: String, _ rink: String, _ source: String) -> Session {
            var x = session(id, start, String(start.prefix(11)) + "23:00", facility: rink)
            x.sourceId = source
            return x
        }
        let feed = Feed(generatedAt: toronto("2026-12-04 18:47"), sources: [
            Source(id: "beaconsfield-weekly-html", validFrom: Day(string: "2026-11-30"), validTo: Day(string: "2026-12-06")),
            Source(id: "beaconsfield-next-week-pdf", validFrom: Day(string: "2026-12-07"), validTo: Day(string: "2026-12-13")),
            Source(id: "ddo-arenas-rule"),
        ], sessions: [
            s("b1", "2026-12-06 14:00", "beaconsfield-arena", "beaconsfield-weekly-html"),
            s("b2", "2026-12-11 19:00", "beaconsfield-arena", "beaconsfield-next-week-pdf"),
            // DDO's last session in the window is Thursday Dec 17: it has no Friday skates.
            s("d1", "2026-12-17 10:00", "ddo-civic-centre-arenas", "ddo-arenas-rule"),
        ])
        let store = FeedStoreHarness.make(feed: feed, now: toronto("2026-12-04 19:00"))
        #expect(store.postedThrough("beaconsfield-arena") == Day(string: "2026-12-13"))  // the PDF's week, not Fri 11
        #expect(store.isPosted(Day(string: "2026-12-12")!, at: "beaconsfield-arena"))
        #expect(!store.isPosted(Day(string: "2026-12-14")!, at: "beaconsfield-arena"))
        #expect(store.postedThrough("ddo-civic-centre-arenas") == Day(string: "2026-12-18"))  // a rule: the window
        #expect(store.notPostedYet(on: Day(string: "2026-12-18")!).map(\.id) == [])
        #expect(!store.isPosted(Day(string: "2026-12-18")!, at: "dorval-covered-rink"))  // nothing in the feed
    }

    @Test func scheduleNamesTheRinksThatHaventPostedTheDay() {
        let feed = Feed(generatedAt: now, facilities: [
            Facility(id: "beaconsfield-arena", name: "Beaconsfield Arena", city: "beaconsfield", kind: .arena),
            Facility(id: "dorval-covered-rink", name: "Dorval Covered Rink", city: "dorval", kind: .covered),
            Facility(id: "beacon-hill-park", name: "Beacon Hill Park", city: "beaconsfield", kind: .outdoor),
        ], sessions: [
            session("b1", "2026-12-13 14:00", "2026-12-13 15:50", facility: "beaconsfield-arena"),
            session("d1", "2026-12-18 09:00", "2026-12-18 10:30"),
        ])
        let store = FeedStoreHarness.make(feed: feed, now: now)
        #expect(store.notPostedYet(on: Day(toronto("2026-12-13 00:00"))).isEmpty)
        #expect(store.notPostedYet(on: Day(toronto("2026-12-15 00:00"))).map(\.id) == ["beaconsfield-arena"])
    }

    @Test func nextSaysWhichDay() {
        #expect(Format.dayPrefix(toronto("2026-12-12 18:00"), now: now) == "")
        #expect(Format.dayPrefix(toronto("2026-12-13 09:00"), now: now) == "tomorrow ")
        #expect(Format.dayPrefix(toronto("2026-12-18 09:00"), now: now) == "Fri ")
        // A week or more out, a bare weekday would read as this coming one.
        #expect(Format.dayPrefix(toronto("2026-12-19 09:00"), now: now) == "Sat Dec 19 ")
        #expect(Format.dayPrefix(toronto("2026-12-22 13:00"), now: now) == "Tue Dec 22 ")
    }
}
