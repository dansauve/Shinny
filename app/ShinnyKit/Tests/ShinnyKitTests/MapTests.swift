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

    @Test func everyLiveFacilityPlots() throws {
        let feed = try Fixtures.live()
        #expect(feed.facilities.allSatisfy { $0.coordinate != nil })
        for f in feed.facilities {
            #expect(Coordinate.westIsland.distance(to: f.coordinate!) < 25_000, "\(f.id) is far from the West Island")
        }
    }
}
