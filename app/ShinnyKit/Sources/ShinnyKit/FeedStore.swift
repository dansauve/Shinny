import Foundation
import Observation

/// The app's one source of state: the current feed, favourites, filters, and what Now and
/// Schedule show. Time comes from `now`, so tests freeze it.
@MainActor
@Observable
public final class FeedStore {
    public private(set) var feed: Feed?
    public private(set) var origin: FeedClient.Origin?
    public private(set) var checkedAt: Date?
    public private(set) var isRefreshing = false
    public private(set) var lastError: String?
    public private(set) var favourites: Favourites

    /// Now's single activity filter; nil is All.
    public var nowFilter: Activity?
    /// Schedule's activities, default Public skate and Family hockey.
    public var scheduleActivities: Set<Activity> = [.publicSkate, .familyHockey]

    @ObservationIgnored public let now: @Sendable () -> Date
    @ObservationIgnored let client: FeedClient?
    @ObservationIgnored let store: KeyValueStore

    /// How long the app waits before refreshing again when it comes back to the foreground.
    public static let foregroundRefreshAfter: TimeInterval = 10 * 60

    public init(client: FeedClient?, store: KeyValueStore, feed: Feed? = nil,
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.client = client
        self.store = store
        self.feed = feed
        self.now = now
        self.favourites = Favourites.load(from: store)
    }

    // MARK: Loading

    /// Shows the copy on disk at once, then asks the network.
    public func start() async {
        if feed == nil, let cached = await client?.cached() {
            apply(cached)
        }
        await refresh()
    }

    public func refresh() async {
        guard let client, !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            apply(try await client.refresh())
            lastError = nil
        } catch {
            lastError = String(describing: error)
        }
    }

    /// Refresh when returning to the foreground, if the last check is old enough.
    public func refreshIfDue() async {
        if let checkedAt, now().timeIntervalSince(checkedAt) < Self.foregroundRefreshAfter { return }
        await refresh()
    }

    func apply(_ result: FeedClient.Result) {
        feed = result.feed
        origin = result.origin
        checkedAt = result.checkedAt
    }

    public var isOffline: Bool { origin == .cacheOffline }

    // MARK: Lookups

    public var facilities: [Facility] { feed?.facilities ?? [] }

    public func facility(_ id: String) -> Facility? { facilities.first { $0.id == id } }

    public func status(for facilityId: String) -> LiveStatus {
        LiveStatus(feed?.status.first { $0.facilityId == facilityId }, now: now())
    }

    public func source(_ id: String?) -> Source? {
        guard let id else { return nil }
        return feed?.sources.first { $0.id == id }
    }

    public func sessions(at facilityId: String) -> [Session] {
        (feed?.sessions ?? []).filter { $0.facilityId == facilityId }.sorted(by: ScheduleLogic.order)
    }

    /// Facilities grouped by city, cities in alphabetical order, facilities by name.
    public func facilitiesByCity(_ list: [Facility]? = nil) -> [(city: String, facilities: [Facility])] {
        let groups = Dictionary(grouping: list ?? facilities, by: \.cityName)
        return groups.keys.sorted().map { ($0, groups[$0]!.sorted { $0.name < $1.name }) }
    }

    // MARK: Now

    private var allSessions: [Session] { feed?.sessions ?? [] }

    /// Now shows the four activities the family goes to; "other" (figure skating, ringette) is
    /// listed on a rink's own page only.
    private var nowSessions: [Session] {
        guard let nowFilter else { return allSessions.filter { $0.activity != .other } }
        return allSessions.filter { $0.activity == nowFilter }
    }

    public var hero: Session? {
        ScheduleLogic.hero(nowSessions, now: now(), favourites: Set(favouriteIds))
    }

    public var laterToday: [Session] {
        let hero = self.hero
        return ScheduleLogic.laterToday(nowSessions, now: now()).filter { $0.id != hero?.id }
    }

    // MARK: Schedule

    public func scheduleSessions(on day: Day) -> [Session] {
        ScheduleLogic.sessions(allSessions, on: day, activities: scheduleActivities)
    }

    public func notices(from first: Day, to last: Day) -> [Notice] {
        (feed?.notices ?? []).filter { $0.from != nil && $0.overlaps(first, last) }
    }

    public func notices(for facilityId: String) -> [Notice] {
        let today = Day(now())
        return (feed?.notices ?? []).filter { $0.facilityId == facilityId && ($0.to.map { $0 >= today } ?? true) }
    }

    // MARK: Favourites

    public var familyIds: [String] { feed?.family.favourites ?? [] }

    public var favouriteIds: [String] { favourites.merged(family: familyIds) }

    public func isFavourite(_ id: String) -> Bool { favouriteIds.contains(id) }

    public func isFamilyFavourite(_ id: String) -> Bool { familyIds.contains(id) }

    /// Stars or unstars. A family favourite is hidden or shown instead.
    public func toggleFavourite(_ id: String) {
        if familyIds.contains(id) {
            if favourites.hiddenFamily.contains(id) { favourites.hiddenFamily.remove(id) }
            else { favourites.hiddenFamily.insert(id) }
        } else if let index = favourites.personal.firstIndex(of: id) {
            favourites.personal.remove(at: index)
        } else {
            favourites.personal.append(id)
        }
        favourites.save(to: store)
    }

    /// Picks up stars changed on another device.
    public func reloadFavourites() { favourites = Favourites.load(from: store) }
}
