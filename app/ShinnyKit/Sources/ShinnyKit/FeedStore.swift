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
    public private(set) var rules: [ReminderRule]
    /// Home, for "Closest to home". Set in Settings.
    public private(set) var home: Coordinate?

    /// Now's single activity filter; nil is All.
    public var nowFilter: Activity?
    /// Schedule's single activity filter; nil is All, as on Now.
    public var scheduleFilter: Activity?

    @ObservationIgnored public let now: @Sendable () -> Date
    @ObservationIgnored let client: FeedClient?
    @ObservationIgnored let store: KeyValueStore
    @ObservationIgnored let reminderStore: ReminderStore
    /// Called after the feed or the rules change, so the app can rebuild its notifications.
    @ObservationIgnored public var onRemindersNeedRebuild: (@MainActor () -> Void)?

    /// How long the app waits before refreshing again when it comes back to the foreground.
    public static let foregroundRefreshAfter: TimeInterval = 10 * 60

    public init(client: FeedClient?, store: KeyValueStore, localStore: KeyValueStore? = nil, feed: Feed? = nil,
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.client = client
        self.store = store
        self.reminderStore = ReminderStore(store: localStore ?? store)
        self.feed = feed
        self.now = now
        self.favourites = Favourites.load(from: store)
        self.rules = ReminderStore(store: localStore ?? store).rules()
        self.homeStore = HomeStore(store: localStore ?? store)
        self.home = HomeStore(store: localStore ?? store).load()
        self.driveStore = DriveStore(store: localStore ?? store)
        self.drives = DriveStore(store: localStore ?? store).load()
    }

    @ObservationIgnored let homeStore: HomeStore
    @ObservationIgnored let driveStore: DriveStore
    /// Measures drives from Home for "Closest to home". Nil (tests, demo) keeps straight lines.
    @ObservationIgnored public var router: (any DrivingRouter)?
    @ObservationIgnored private var isMeasuringDrives = false
    /// Drives from Home in metres, keyed by `DriveStore.key(from:to:)`.
    public private(set) var drives: [String: Double]

    public func setHome(_ coordinate: Coordinate?) {
        home = coordinate
        homeStore.save(coordinate)
        driveStore.save(drives, home: coordinate)
        drives = driveStore.load()
    }

    // MARK: Map

    public func mapFacilities(_ layer: MapLayer) -> [Facility] {
        MapLogic.facilities(layer, facilities: facilities, status: { self.status(for: $0) },
                            sessions: feed?.sessions ?? [], now: now())
    }

    /// Places nearest Home, by road where measured.
    public func closestToHome(limit: Int = 8) -> [NearbyFacility] {
        guard let home else { return [] }
        var byRoad: [String: Double] = [:]
        for f in facilities {
            if let c = f.coordinate, let metres = drives[DriveStore.key(from: home, to: c)] { byRoad[f.id] = metres }
        }
        return MapLogic.closest(to: home, facilities: facilities, drives: byRoad, limit: limit)
    }

    /// Measures the drive to each place near Home not measured yet (the nearest
    /// `MapLogic.driveCandidates` in a straight line), then shows them all at once so the list
    /// re-sorts once. Each drive leaves at the next 3 a.m. (`MapLogic.quietDeparture`), so live
    /// traffic doesn't reorder the list. A failure (offline, Apple Maps busy) keeps what was
    /// measured; the next call picks up the rest.
    public func measureDrives() async {
        guard let router, let home, !isMeasuringDrives else { return }
        isMeasuringDrives = true
        defer { isMeasuringDrives = false }
        var measured = drives
        let departing = MapLogic.quietDeparture(after: now())
        for item in MapLogic.closest(to: home, facilities: facilities, limit: MapLogic.driveCandidates) {
            guard let c = item.facility.coordinate else { continue }
            let key = DriveStore.key(from: home, to: c)
            guard measured[key] == nil else { continue }
            guard let metres = try? await router.drivingMetres(from: home, to: c, departing: departing) else { break }
            measured[key] = metres
        }
        guard self.home == home, measured != drives else { return }
        drives = measured
        driveStore.save(measured, home: home)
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
        onRemindersNeedRebuild?()
    }

    /// Replaces the feed (tests, and the demo's "after" feed).
    public func replaceFeed(_ feed: Feed) {
        self.feed = feed
        onRemindersNeedRebuild?()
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

    /// Now shows the activities the family goes to; "other" (figure skating, preschool) is
    /// listed on a rink's own page only. A filter keeps a session that counts as that activity
    /// at all, so "mini shinny / ringette" is under Shinny and under Ringette.
    private var nowSessions: [Session] {
        guard let nowFilter else { return allSessions.filter { $0.activity != .other } }
        return allSessions.filter { $0.activities.contains(nowFilter) }
    }

    public var hero: Session? {
        ScheduleLogic.hero(nowSessions, now: now(), favourites: Set(favouriteIds))
    }

    /// The other sessions on right now, beside the hero, in the same order: on a Sunday
    /// afternoon five or six run at once, and "Later today" only lists what hasn't started.
    public var alsoOnNow: [Session] {
        let hero = self.hero
        return ScheduleLogic.onNow(nowSessions, now: now(), favourites: Set(favouriteIds)).filter { $0.id != hero?.id }
    }

    public var laterToday: [Session] {
        let hero = self.hero
        return ScheduleLogic.laterToday(nowSessions, now: now()).filter { $0.id != hero?.id }
    }

    // MARK: Schedule

    /// The day's sessions for the activity picked; All is every activity the app filters on, so
    /// "other" (figure skating, preschool) stays on a rink's own page, as on Now.
    public func scheduleSessions(on day: Day) -> [Session] {
        ScheduleLogic.sessions(allSessions, on: day, activities: scheduleFilter.map { [$0] } ?? Set(Activity.filterable))
    }

    /// The feed carries today and the next 14 days.
    public static let windowDays = 14

    /// The last day a rink's schedule covers: the latest `validTo` among the sources it has
    /// sessions from, where a rule or a weekly template (no `validTo`) covers the feed's whole
    /// window. Its last session alone would say DDO "hasn't posted" Fridays it simply has none
    /// of. Nil for a rink with no sessions.
    public func postedThrough(_ facilityId: String) -> Day? {
        guard let feed else { return nil }
        let sessions = feed.sessions.filter { $0.facilityId == facilityId }
        guard let last = ScheduleLogic.lastDay(sessions) else { return nil }
        let ids = Set(sessions.compactMap(\.sourceId))
        let windowEnd = Day(feed.generatedAt).adding(days: Self.windowDays)
        let ends = feed.sources.filter { ids.contains($0.id) }.map { min($0.validTo ?? windowEnd, windowEnd) }
        return max(ends.max() ?? last, last)
    }

    /// Whether a day with no sessions at a rink means nothing is on (true) or the city hasn't
    /// posted that far (false).
    public func isPosted(_ day: Day, at facilityId: String) -> Bool {
        postedThrough(facilityId).map { day <= $0 } ?? false
    }

    /// Rinks with a schedule in the feed that stops before `day`: on that day they show nothing
    /// because the city hasn't posted it, not because nothing is on.
    public func notPostedYet(on day: Day) -> [Facility] {
        let withSessions = Set(allSessions.map(\.facilityId))
        return facilities.filter { withSessions.contains($0.id) && !isPosted(day, at: $0.id) }
            .sorted { $0.name < $1.name }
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

    // MARK: Reminders

    public func rule(for session: Session) -> ReminderRule? {
        rules.first { $0.covers(session) && $0.isWeekly == false } ?? rules.first { $0.covers(session) }
    }

    public func isReminded(_ session: Session) -> Bool { rules.contains { $0.covers(session) } }

    /// Sets the reminder for `session`: weekly on its slot, or for this session alone. Replaces
    /// any rule already covering it.
    public func setReminder(for session: Session, lead: LeadTime, weekly: Bool, notifyIfCancelled: Bool) {
        rules.removeAll { $0.covers(session) }
        let kind: ReminderRule.Kind = weekly ? .weekly(WeeklySlot(session)) : .once(SessionRef(session))
        rules.append(ReminderRule(kind: kind, lead: lead, notifyIfCancelled: notifyIfCancelled))
        reminderStore.save(rules: rules)
        onRemindersNeedRebuild?()
    }

    public func removeReminder(for session: Session) {
        rules.removeAll { $0.covers(session) }
        reminderStore.save(rules: rules)
        onRemindersNeedRebuild?()
    }

    /// What should be pending now, nearest first, at most 64.
    public func plannedReminders() -> [PlannedReminder] {
        ReminderPlanner.plan(rules: rules, sessions: feed?.sessions ?? [], facilities: facilities, now: now())
    }

    /// Reminded sessions that vanished since the last rebuild; records this rebuild's plan, plus
    /// the vanished ones not confirmed yet (their rink's status is stale).
    public func takeCancellationsAndRecord(_ planned: [PlannedReminder]) -> [Cancellation] {
        // A rule removed since isn't the family's concern any more, even if its session went.
        let ruleIds = Set(rules.map(\.id))
        let previous = reminderStore.planned().filter { ruleIds.contains($0.ruleId) }
        guard let feed else {
            reminderStore.save(planned: planned)
            return []
        }
        let gone = ReminderPlanner.cancellations(previous: previous, sessions: feed.sessions,
                                                 facilities: feed.facilities, status: feed.status, now: now())
        let plannedIds = Set(planned.map(\.id))
        let unsure = ReminderPlanner.unconfirmed(previous: previous, sessions: feed.sessions, status: feed.status, now: now())
        reminderStore.save(planned: planned + unsure.filter { !plannedIds.contains($0.id) })
        return gone
    }
}
