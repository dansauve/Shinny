import Foundation
import Testing
@testable import ShinnyKit

@MainActor
enum FeedStoreHarness {
    static func make(feed: Feed?, now: Date, store: KeyValueStore = MemoryKeyValueStore()) -> FeedStore {
        FeedStore(client: nil, store: store, feed: feed, now: Frozen(date: now).now)
    }
}

final class FakeLoader: HTTPLoader, @unchecked Sendable {
    var responses: [(Int, Data, [String: String])] = []
    var requests: [URLRequest] = []
    var fail = false

    func load(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        if fail { throw URLError(.notConnectedToInternet) }
        let (code, data, headers) = responses.removeFirst()
        return (data, HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: headers)!)
    }
}

@Suite struct FeedClientTests {
    let url = URL(string: "https://example.test/v1/feed.json")!

    func tempCache() -> FeedCache {
        FeedCache(directory: FileManager.default.temporaryDirectory.appending(path: "shinny-\(UUID().uuidString)"))
    }

    @Test func etagThen304ThenOffline() async throws {
        let data = try Data(contentsOf: Fixtures.sampleURL)
        let loader = FakeLoader()
        loader.responses = [(200, data, ["ETag": "\"abc\""]), (304, Data(), [:])]
        let client = FeedClient(url: url, loader: loader, cache: tempCache())

        let first = try await client.refresh()
        #expect(first.origin == .network)
        #expect(loader.requests[0].value(forHTTPHeaderField: "If-None-Match") == nil)

        let second = try await client.refresh()
        #expect(second.origin == .notModified)
        #expect(loader.requests[1].value(forHTTPHeaderField: "If-None-Match") == "\"abc\"")
        #expect(second.feed == first.feed)

        loader.fail = true
        let third = try await client.refresh()
        #expect(third.origin == .cacheOffline)
        #expect(third.feed.sessions.count == 6)
    }

    @Test func noCacheAndNoNetworkThrows() async {
        let loader = FakeLoader()
        loader.fail = true
        let client = FeedClient(url: url, loader: loader, cache: tempCache())
        await #expect(throws: (any Error).self) { try await client.refresh() }
    }

    @Test func aBrokenOrFutureFeedKeepsTheCache() async throws {
        let good = try Data(contentsOf: Fixtures.sampleURL)
        let loader = FakeLoader()
        loader.responses = [(200, good, ["ETag": "1"]), (200, Data("{oops".utf8), [:]),
                            (200, Data(#"{"version":2,"generatedAt":"2027-01-01T00:00:00Z"}"#.utf8), [:])]
        let client = FeedClient(url: url, loader: loader, cache: tempCache())
        _ = try await client.refresh()
        #expect(try await client.refresh().origin == .cacheOffline)
        #expect(try await client.refresh().feed.sessions.count == 6)
    }

    @Test func anOlderFeedFromTheCDNNeverReplacesANewerOne() async throws {
        func feed(_ at: String, _ name: String) -> Data {
            Data(#"{"version":1,"generatedAt":"\#(at)","facilities":[{"id":"f","name":"\#(name)","city":"dorval","kind":"arena"}]}"#.utf8)
        }
        let loader = FakeLoader()
        loader.responses = [(200, feed("2026-12-12T15:17:00Z", "New"), ["ETag": "\"n\""]),
                            (200, feed("2026-12-12T14:47:00Z", "Old"), ["ETag": "\"o\""]),
                            (304, Data(), [:])]
        let cache = tempCache()
        let client = FeedClient(url: url, loader: loader, cache: cache, now: Frozen(date: toronto("2026-12-12 10:30")).now)
        _ = try await client.refresh()
        let second = try await client.refresh()
        #expect(second.origin == .notModified)
        #expect(second.feed.facilities.map(\.name) == ["New"])
        #expect(second.checkedAt == toronto("2026-12-12 10:30"))
        #expect(cache.read()?.feed.facilities.map(\.name) == ["New"])
        _ = try await client.refresh()
        #expect(loader.requests[2].value(forHTTPHeaderField: "If-None-Match") == "\"n\"")
    }

    @Test @MainActor func storeShowsTheCacheThenRefreshes() async throws {
        let cache = tempCache()
        try cache.write(data: Data(contentsOf: Fixtures.sampleURL), meta: .init(etag: "1", fetchedAt: Date()))
        let loader = FakeLoader()
        loader.fail = true
        let store = FeedStore(client: FeedClient(url: url, loader: loader, cache: cache), store: MemoryKeyValueStore(),
                              now: Frozen(date: toronto("2026-12-12 09:40")).now)
        await store.start()
        #expect(store.feed?.sessions.count == 6)
        #expect(store.isOffline)
        #expect(store.hero?.id == "3f1c9a")
    }
}

@Suite @MainActor struct FeedStoreTests {
    @Test func nowFiltersAndLaterToday() throws {
        let store = FeedStoreHarness.make(feed: try Fixtures.sample(), now: toronto("2026-12-12 09:40"))
        #expect(store.hero?.id == "3f1c9a")
        #expect(store.laterToday.map(\.id) == ["a77e02", "b9d410", "c0e5b7", "e81d07", "f2a6c3"])
        store.nowFilter = .familyHockey
        #expect(store.hero?.id == "a77e02")
        #expect(store.laterToday.isEmpty)
    }

    /// Ringette is its own filter, and a mixed "mini shinny / ringette" is under both.
    @Test func ringetteFilterIncludesMixedSessions() throws {
        let store = FeedStoreHarness.make(feed: try Fixtures.sample(), now: toronto("2026-12-12 09:40"))
        store.nowFilter = .ringette
        #expect(store.hero?.id == "e81d07")
        #expect(store.laterToday.map(\.id) == ["f2a6c3"])
        store.nowFilter = .shinny
        #expect(store.hero?.id == "b9d410")
        #expect(store.laterToday.map(\.id) == ["f2a6c3"])

        let day = Day(year: 2026, month: 12, day: 12)
        store.scheduleFilter = .ringette
        #expect(store.scheduleSessions(on: day).map(\.id) == ["e81d07", "f2a6c3"])
        store.scheduleFilter = .shinny
        #expect(store.scheduleSessions(on: day).map(\.id) == ["b9d410", "f2a6c3"])
    }

    /// Schedule's filter works as Now's: All to start, every activity the family goes to but not
    /// "other", and one tap focuses on one activity.
    @Test func scheduleFilterIsAllOrOne() throws {
        let store = FeedStoreHarness.make(feed: try Fixtures.sample(), now: toronto("2026-12-12 09:40"))
        let day = Day(year: 2026, month: 12, day: 12)
        #expect(store.scheduleFilter == nil)
        #expect(store.scheduleSessions(on: day).map(\.id) == ["3f1c9a", "a77e02", "b9d410", "c0e5b7", "e81d07", "f2a6c3"])
        store.scheduleFilter = .publicSkate
        #expect(store.scheduleSessions(on: day).map(\.id) == ["3f1c9a", "c0e5b7"])
        store.scheduleFilter = nil
        #expect(store.scheduleSessions(on: day).count == 6)

        let withOther = FeedStoreHarness.make(feed: Feed(generatedAt: Date(), sessions: [
            session("skate", "2026-12-06 13:00", "2026-12-06 14:00"),
            session("fig", "2026-12-06 14:00", "2026-12-06 15:00", activity: .other),
        ]), now: toronto("2026-12-06 09:00"))
        #expect(withOther.scheduleSessions(on: Day(year: 2026, month: 12, day: 6)).map(\.id) == ["skate"])
    }

    @Test func everySessionOnNowIsShown() {
        // Sunday 2:15 PM in the live feed: six on at once.
        let feed = Feed(generatedAt: Date(), sessions: [
            session("bob", "2026-12-06 13:00", "2026-12-06 14:20", facility: "bob-birnie-arena"),
            session("ddo", "2026-12-06 13:30", "2026-12-06 15:00", facility: "ddo-civic-centre-arenas"),
            session("bea", "2026-12-06 14:00", "2026-12-06 15:50", facility: "beaconsfield-arena"),
            session("fig", "2026-12-06 14:00", "2026-12-06 15:00", facility: "kirkland-arena", activity: .other),
            session("dor", "2026-12-06 14:15", "2026-12-06 15:45", activity: .shinny),
            session("eve", "2026-12-06 18:00", "2026-12-06 19:00"),
        ])
        let store = FeedStoreHarness.make(feed: feed, now: toronto("2026-12-06 14:15"))
        // Most time left first; Bob-Birnie ends in 5 minutes, so it goes last. No "other".
        #expect(store.hero?.id == "bea")
        #expect(store.alsoOnNow.map(\.id) == ["dor", "ddo", "bob"])
        #expect(store.laterToday.map(\.id) == ["eve"])
        store.nowFilter = .shinny
        #expect(store.hero?.id == "dor")
        #expect(store.alsoOnNow.isEmpty)
        // A favourite comes first, card included.
        let starred = FeedStoreHarness.make(feed: feed, now: toronto("2026-12-06 14:15"))
        starred.toggleFavourite("ddo-civic-centre-arenas")
        #expect(starred.hero?.id == "ddo")
        #expect(starred.alsoOnNow.map(\.id) == ["bea", "dor", "bob"])
    }

    @Test func nowLeavesOutOtherActivities() {
        let feed = Feed(generatedAt: Date(), sessions: [
            session("fig", "2026-12-12 10:00", "2026-12-12 11:00", activity: .other),
            session("pub", "2026-12-12 12:00", "2026-12-12 13:00"),
        ])
        let store = FeedStoreHarness.make(feed: feed, now: toronto("2026-12-12 09:00"))
        #expect(store.hero?.id == "pub")
        #expect(store.laterToday.isEmpty)
    }

    @Test func scheduleShowsNoticesInItsWindow() throws {
        let store = FeedStoreHarness.make(feed: try Fixtures.sample(), now: toronto("2026-12-12 08:00"))
        let day = Day(year: 2026, month: 12, day: 12)
        #expect(store.notices(from: day, to: day.adding(days: 6)).isEmpty)
        #expect(store.notices(from: day, to: day.adding(days: 9)).count == 1)
    }

    @Test func favouritesArePersonalStars() throws {
        let kv = MemoryKeyValueStore()
        // The saved live feed still carries the old shared "family" list: it stars nothing.
        let store = FeedStoreHarness.make(feed: try Fixtures.live(), now: Date(), store: kv)
        #expect(store.favouriteIds.isEmpty)
        store.toggleFavourite("ddo-terry-fox-park")
        store.toggleFavourite("kirkland-arena")
        #expect(store.favouriteIds == ["ddo-terry-fox-park", "kirkland-arena"])
        #expect(store.isFavourite("kirkland-arena") && !store.isFavourite("beaconsfield-arena"))
        // Saved, and read back by a new store (another launch).
        let again = FeedStoreHarness.make(feed: try Fixtures.live(), now: Date(), store: kv)
        #expect(again.favouriteIds == store.favouriteIds)
        again.toggleFavourite("ddo-terry-fox-park")
        #expect(again.favouriteIds == ["kirkland-arena"])
        #expect(Favourites.load(from: kv).personal == ["kirkland-arena"])
    }

    @Test func facilitiesGroupByCity() throws {
        let store = FeedStoreHarness.make(feed: try Fixtures.live(), now: Date())
        let groups = store.facilitiesByCity()
        let cities = groups.map(\.city)
        #expect(cities == cities.sorted())
        #expect(cities.contains("DDO") && cities.contains("Pointe-Claire"))
        // One list for arenas and outdoor rinks: a city's arenas lead it, then the rest by name.
        for group in groups {
            let arenas = group.facilities.prefix { $0.kind.isIndoorLike }
            let rest = group.facilities.dropFirst(arenas.count)
            #expect(!rest.contains { $0.kind.isIndoorLike }, "\(group.city)")
            #expect(arenas.map(\.name) == arenas.map(\.name).sorted())
            #expect(rest.map(\.name) == rest.map(\.name).sorted())
        }
        // By name alone Centennial Park and the Arboretum would come first.
        #expect(groups.first { $0.city == "DDO" }?.facilities.first?.id == "ddo-civic-centre-arenas")
        #expect(groups.first { $0.city == "Dorval" }?.facilities.first?.id == "dorval-covered-rink")
    }
}
