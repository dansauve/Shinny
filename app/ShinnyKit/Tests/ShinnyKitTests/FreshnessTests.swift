import Foundation
import Testing
@testable import ShinnyKit

@Suite struct FreshnessTests {
    let now = toronto("2026-12-12 09:40")

    @Test func aFreshStatusSaysHowLongAgo() {
        let s = FacilityStatus(facilityId: "f", state: .open, observedAt: toronto("2026-12-12 09:34"))
        let live = LiveStatus(s, now: now)
        #expect(live.tone == .open)
        #expect(live.label == "Open")
        #expect(live.freshnessLine(now: now, site: "ville.dorval.qc.ca") == "Checked 6 min ago on ville.dorval.qc.ca")
    }

    @Test func theCitysOwnStampWins() {
        let s = FacilityStatus(facilityId: "f", state: .good, cityUpdatedAt: toronto("2026-12-12 07:41"),
                               observedAt: toronto("2026-12-12 09:34"))
        #expect(LiveStatus(s, now: now).freshnessLine(now: now) == "Checked 1 h ago")
    }

    @Test func overADayOldIsGrey() {
        let s = FacilityStatus(facilityId: "f", state: .closed, cityUpdatedAt: toronto("2026-03-25 12:27"),
                               observedAt: toronto("2026-12-12 09:34"))
        let live = LiveStatus(s, now: now)
        #expect(live.tone == .old)
        #expect(live.freshnessLine(now: now) == "Not updated since Mar 25")
        let justUnder = FacilityStatus(facilityId: "f", state: .open, observedAt: toronto("2026-12-11 09:41"))
        #expect(LiveStatus(justUnder, now: now).tone == .open)
    }

    @Test func theFeedsAgeIsWhenItWasBuilt() {
        let feed = Feed(generatedAt: toronto("2026-12-12 09:17"))
        #expect(FeedAge.line(feed, now: now) == "Updated 23 min ago")
        #expect(!FeedAge.isBehind(feed, now: now))
        // The night's gap (22:47 to 6:17) is normal.
        let overnight = Feed(generatedAt: toronto("2026-12-11 22:47"))
        #expect(FeedAge.line(overnight, now: toronto("2026-12-12 06:10")) == "Updated 7 h ago")
        // Builds stopped: the phone may have checked a minute ago, the data is still old.
        let stopped = Feed(generatedAt: toronto("2026-12-10 22:47"))
        #expect(FeedAge.isBehind(stopped, now: now))
        #expect(FeedAge.line(stopped, now: now) == "Not updated since Dec 10")
    }

    @Test func staleIsGreyEvenWhenRecent() {
        let s = FacilityStatus(facilityId: "f", state: .open, observedAt: toronto("2026-12-12 09:00"), stale: true)
        #expect(LiveStatus(s, now: now).tone == .old)
    }

    @Test func noStatusEntrySaysCheckInPerson() {
        let live = LiveStatus(nil, now: now)
        #expect(live == .noLiveStatus)
        #expect(live.freshnessLine(now: now) == "No live status, check in person")
    }

    @Test func unknownShowsTheCitysWords() {
        let s = FacilityStatus(facilityId: "f", state: .unknown, rawLabel: "Not yet published", observedAt: now)
        #expect(LiveStatus(s, now: now).label == "Not yet published")
        #expect(LiveStatus(s, now: now).tone == .none)
    }

    @Test @MainActor func liveSnapshotFacilitiesWithoutStatus() throws {
        let feed = try Fixtures.live()
        let store = FeedStoreHarness.make(feed: feed, now: toronto("2026-12-02 09:00"))
        #expect(store.status(for: "kirkland-arena") == .noLiveStatus)
        if case .known(let k) = store.status(for: "ddo-coolbrooke-park") { #expect(k.isOld) } else { Issue.record("expected a status") }
    }
}
