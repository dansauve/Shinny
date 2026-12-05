import Foundation
import Testing
@testable import ShinnyKit

@Suite @MainActor struct MapTests {
    @Test func distancesAreRight() {
        // Dorval Covered Rink to Beaconsfield Arena, about 9 km.
        let dorval = Coordinate(latitude: 45.4475, longitude: -73.7445)
        let beaconsfield = Coordinate(latitude: 45.427, longitude: -73.86)
        let d = dorval.distance(to: beaconsfield)
        #expect(d > 9_000 && d < 9_400)
        #expect(MapLogic.distanceLabel(820) == "800 m")
        #expect(MapLogic.distanceLabel(2_140) == "2.1 km")
        #expect(MapLogic.distanceLabel(12_600) == "13 km")
    }

    @Test func layersFilter() throws {
        let store = FeedStoreHarness.make(feed: try Fixtures.sample(), now: toronto("2026-12-12 09:40"))
        #expect(store.mapFacilities(.all).count == 5)
        #expect(Set(store.mapFacilities(.arenas).map(\.id)) == ["dorval-covered-rink", "beaconsfield-arena", "kirkland-arena", "bob-birnie-arena"])
        #expect(store.mapFacilities(.outdoor).map(\.id) == ["ddo-terry-fox-park"])
        // Dorval is open (status and a session on), Terry-Fox has good ice (fresh), the others have nothing on.
        #expect(Set(store.mapFacilities(.openNow).map(\.id)) == ["dorval-covered-rink", "ddo-terry-fox-park"])
        // At 10:40 Kirkland's family hockey is on too: the same data the Now screen shows.
        let later = FeedStoreHarness.make(feed: try Fixtures.sample(), now: toronto("2026-12-12 10:40"))
        #expect(later.mapFacilities(.openNow).map(\.id).contains("kirkland-arena"))
        #expect(later.hero.map { later.mapFacilities(.openNow).map(\.id).contains($0.facilityId) } == true)
    }

    @Test func oldStatusIsntOpenNow() throws {
        let store = FeedStoreHarness.make(feed: try Fixtures.sample(), now: toronto("2026-12-14 09:40"))
        #expect(!store.mapFacilities(.openNow).map(\.id).contains("ddo-terry-fox-park"))
    }

    @Test func aFreshClosedStatusWinsOverTheSchedule() {
        let rink = Facility(id: "dorval-covered-rink", name: "Covered", city: "dorval", kind: .covered)
        let on = session("s", "2026-12-12 09:00", "2026-12-12 10:30")
        let at = toronto("2026-12-12 09:40")
        let closed = LiveStatus(FacilityStatus(facilityId: rink.id, state: .closed, observedAt: toronto("2026-12-12 09:17")), now: at)
        #expect(!MapLogic.isOpenNow(rink, status: closed, sessions: [on], now: at))
        // An old "closed" says nothing about now: the schedule decides.
        let old = LiveStatus(FacilityStatus(facilityId: rink.id, state: .closed, observedAt: toronto("2026-12-10 09:17")), now: at)
        #expect(MapLogic.isOpenNow(rink, status: old, sessions: [on], now: at))
        #expect(MapLogic.isOpenNow(rink, status: .noLiveStatus, sessions: [on], now: at))
    }

    @Test func aSeasonStatusDoesntMakeARinkOpenOutsideItsHours() {
        let holleuffer = Facility(id: "kirkland-holleuffer-park", name: "Holleuffer", city: "kirkland", kind: .outdoor)
        let good = { (at: Date) in
            LiveStatus(FacilityStatus(facilityId: holleuffer.id, state: .good, cityUpdatedAt: toronto("2026-12-04 18:45")), now: at)
        }
        let hours = [session("h1", "2026-12-04 19:15", "2026-12-04 21:30", facility: holleuffer.id),
                     session("h2", "2026-12-04 21:30", "2026-12-04 22:30", facility: holleuffer.id, activity: .shinny)]
        #expect(MapLogic.isOpenNow(holleuffer, status: good(toronto("2026-12-04 19:30")), sessions: hours, now: toronto("2026-12-04 19:30")))
        #expect(!MapLogic.isOpenNow(holleuffer, status: good(toronto("2026-12-04 23:00")), sessions: hours, now: toronto("2026-12-04 23:00")))
        // No hours in the feed today: the city's word is all there is.
        let pond = Facility(id: "kirkland-park", name: "Kirkland Park", city: "kirkland", kind: .outdoor)
        let open = LiveStatus(FacilityStatus(facilityId: pond.id, state: .open, cityUpdatedAt: toronto("2026-12-04 18:45")), now: toronto("2026-12-04 23:00"))
        #expect(MapLogic.isOpenNow(pond, status: open, sessions: hours, now: toronto("2026-12-04 23:00")))
        // The covered rink "Open" for the season, at night after its last session.
        let covered = Facility(id: "dorval-covered-rink", name: "Covered", city: "dorval", kind: .covered)
        let night = toronto("2026-12-04 23:30")
        let coveredOpen = LiveStatus(FacilityStatus(facilityId: covered.id, state: .open, observedAt: toronto("2026-12-04 22:47")), now: night)
        let evening = [session("c1", "2026-12-04 19:30", "2026-12-04 21:00")]
        #expect(!MapLogic.isOpenNow(covered, status: coveredOpen, sessions: evening, now: night))
        // Figure skating alone doesn't open an arena to the family.
        let fig = [session("f", "2026-12-04 19:00", "2026-12-04 20:00", facility: covered.id, activity: .other)]
        #expect(!MapLogic.isOpenNow(covered, status: .noLiveStatus, sessions: fig, now: toronto("2026-12-04 19:30")))
    }

    @Test func closestToHome() throws {
        let kv = MemoryKeyValueStore()
        let store = FeedStoreHarness.make(feed: try Fixtures.sample(), now: Date(), store: kv)
        #expect(store.closestToHome().isEmpty)
        store.setHome(Coordinate(latitude: 45.445, longitude: -73.75)) // near Dorval
        let near = store.closestToHome(limit: 3)
        #expect(near.first?.facility.id == "dorval-covered-rink")
        #expect(near.count == 3)
        #expect(zip(near, near.dropFirst()).allSatisfy { $0.metres <= $1.metres })
        #expect(FeedStoreHarness.make(feed: nil, now: Date(), store: kv).home == store.home)
    }

    /// Home on one side of a highway: the arena across it is closest in a straight line, but the
    /// park on Home's side is the shorter drive, so it comes first, marked by road.
    @Test func closestGoesByRoad() async throws {
        let kv = MemoryKeyValueStore()
        let now = Date()
        let store = FeedStoreHarness.make(feed: try Fixtures.sample(), now: now, store: kv)
        let home = Coordinate(latitude: 45.445, longitude: -73.75)
        store.setHome(home)
        let straight = store.closestToHome(limit: 2)
        #expect(straight.allSatisfy { !$0.byRoad })
        let first = try #require(straight.first), second = try #require(straight.dropFirst().first)

        // The straight-line nearest is a long drive; the second is a short one.
        let router = FakeRouter(metres: [first.facility.id: 3_900, second.facility.id: 1_200], store: store)
        store.router = router
        await store.measureDrives()
        let byRoad = store.closestToHome(limit: 2)
        #expect(byRoad.map(\.facility.id) == [second.facility.id, first.facility.id])
        #expect(byRoad.allSatisfy { $0.byRoad })
        #expect(byRoad.map(\.metres) == [1_200, 3_900])

        // Every drive leaves at the next quiet hour, not now, so live traffic can't reorder them.
        #expect(Set(router.departures) == [MapLogic.quietDeparture(after: now)])

        // Kept on the phone: asked once per Home, even after a relaunch.
        let asked = router.asked.count
        #expect(asked == min(MapLogic.driveCandidates, store.facilities.count))
        await store.measureDrives()
        let relaunched = FeedStoreHarness.make(feed: try Fixtures.sample(), now: Date(), store: kv)
        relaunched.router = router
        await relaunched.measureDrives()
        #expect(router.asked.count == asked)
        #expect(relaunched.closestToHome(limit: 1).first?.facility.id == second.facility.id)

        // A new Home measures again and forgets the old one's drives.
        store.setHome(Coordinate(latitude: 45.43, longitude: -73.86))
        #expect(store.closestToHome().allSatisfy { !$0.byRoad })
        #expect(store.drives.isEmpty)
    }

    /// Offline or Apple Maps busy: what was measured stays, the rest stay straight lines, and the
    /// next try picks up where it stopped.
    @Test func aFailedDriveKeepsTheRest() async throws {
        let store = FeedStoreHarness.make(feed: try Fixtures.sample(), now: Date())
        store.setHome(Coordinate(latitude: 45.445, longitude: -73.75))
        let router = FakeRouter(metres: [:], store: store)
        router.failAfter = 1
        store.router = router
        await store.measureDrives()
        #expect(store.closestToHome().filter { $0.byRoad }.count == 1)
        router.failAfter = nil
        await store.measureDrives()
        #expect(store.closestToHome().allSatisfy { $0.byRoad })
    }

    @Test func drivesSurviveTheirStorage() {
        let kv = MemoryKeyValueStore()
        let home = Coordinate(latitude: 45.445, longitude: -73.75), rink = Coordinate(latitude: 45.4497, longitude: -73.7553)
        let other = Coordinate(latitude: 45.43, longitude: -73.86)
        let drives = [DriveStore.key(from: home, to: rink): 3_912.4, DriveStore.key(from: other, to: rink): 9_000]
        DriveStore(store: kv).save(drives, home: home)
        #expect(DriveStore(store: kv).load() == [DriveStore.key(from: home, to: rink): 3_912])
        DriveStore(store: kv).save(drives, home: nil)
        #expect(DriveStore(store: kv).load().isEmpty)
    }

    /// Drives measured in live traffic (before Dec 2026) are never shown: each place is measured
    /// again for 3 a.m., and the old list is emptied.
    @Test func liveTrafficDrivesAreRetired() async throws {
        let kv = MemoryKeyValueStore()
        let home = Coordinate(latitude: 45.4353, longitude: -73.8616)
        HomeStore(store: kv).save(home)
        let ecclestone = Coordinate(latitude: 45.4632, longitude: -73.8574)
        kv.set(["\(DriveStore.key(from: home, to: ecclestone))=10016"], forKey: "home.drives")

        let store = FeedStoreHarness.make(feed: try Fixtures.sample(), now: Date(), store: kv)
        #expect(store.drives.isEmpty)
        store.router = FakeRouter(metres: [:], store: store)
        await store.measureDrives()
        #expect(!store.drives.isEmpty)
        #expect(kv.stringArray(forKey: "home.drives") == [])
    }

    /// The next 3 a.m. in Toronto, strictly after now, on either side of both DST changes.
    @Test func drivesLeaveAtTheNextQuietHour() {
        func toronto(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int = 0) -> Date {
            Toronto.calendar.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
        }
        #expect(MapLogic.quietDeparture(after: toronto(2026, 12, 5, 11, 50)) == toronto(2026, 12, 6, 3))
        #expect(MapLogic.quietDeparture(after: toronto(2026, 12, 6, 2, 30)) == toronto(2026, 12, 6, 3))
        #expect(MapLogic.quietDeparture(after: toronto(2026, 12, 6, 3)) == toronto(2026, 12, 7, 3))
        // Spring forward (Mar 14, 2027, 2 a.m. skipped) and fall back (Nov 7, 2027, 1 a.m. twice).
        // 3 a.m. EDT is 07:00 UTC; 3 a.m. EST is 08:00 UTC.
        #expect(MapLogic.quietDeparture(after: toronto(2027, 3, 13, 22)) == Date(timeIntervalSince1970: 1_805_007_600))
        #expect(MapLogic.quietDeparture(after: toronto(2027, 11, 6, 22)) == Date(timeIntervalSince1970: 1_825_574_400))
    }

    @Test func everyLiveFacilityPlots() throws {
        let feed = try Fixtures.live()
        #expect(feed.facilities.allSatisfy { $0.coordinate != nil })
        for f in feed.facilities {
            #expect(Coordinate.westIsland.distance(to: f.coordinate!) < 25_000, "\(f.id) is far from the West Island")
        }
    }
}

/// Stands in for Apple Maps: a fixed drive per facility (or 1.5 times the straight line), and
/// a failure after `failAfter` answers.
@MainActor
final class FakeRouter: DrivingRouter {
    let metres: [String: Double]
    let store: FeedStore
    var failAfter: Int?
    private(set) var asked: [Coordinate] = []
    private(set) var departures: [Date] = []

    init(metres: [String: Double], store: FeedStore) {
        self.metres = metres
        self.store = store
    }

    func drivingMetres(from: Coordinate, to: Coordinate, departing: Date) async throws -> Double {
        if let failAfter, asked.count >= failAfter { throw URLError(.notConnectedToInternet) }
        asked.append(to)
        departures.append(departing)
        if let id = store.facilities.first(where: { $0.coordinate == to })?.id, let m = metres[id] { return m }
        return from.distance(to: to) * 1.5
    }
}
