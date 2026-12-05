import Foundation

/// Now / next and day grouping over a feed's sessions. Pure functions of the feed and `now`,
/// all in Toronto time.
public enum ScheduleLogic {
    /// After this hour "Later today" is over: the hero looks to tomorrow.
    public static let cutoffHour = 23

    /// Sessions in progress at `now`, earliest start first.
    public static func inProgress(_ sessions: [Session], now: Date) -> [Session] {
        sessions.filter { $0.isInProgress(at: now) }.sorted(by: order)
    }

    /// Sessions starting after `now` and before the end of today, unless it's past the cutoff.
    public static func laterToday(_ sessions: [Session], now: Date) -> [Session] {
        guard Toronto.hour(now) < cutoffHour else { return [] }
        let endOfToday = Day(now).end
        return sessions.filter { $0.start > now && $0.start < endOfToday }.sorted(by: order)
    }

    /// Long enough left to be worth heading out for.
    public static let worthGoingFor: TimeInterval = 30 * 60

    /// Sessions on now, most useful first: those with half an hour or more left before ones
    /// nearly over, then the family's favourites, then the most time left (a session that just
    /// started beats one that's winding down).
    public static func onNow(_ sessions: [Session], now: Date, favourites: Set<String> = []) -> [Session] {
        inProgress(sessions, now: now).sorted { a, b in
            let aWorth = a.end.timeIntervalSince(now) >= worthGoingFor
            let bWorth = b.end.timeIntervalSince(now) >= worthGoingFor
            if aWorth != bWorth { return aWorth }
            let aFavourite = favourites.contains(a.facilityId), bFavourite = favourites.contains(b.facilityId)
            if aFavourite != bFavourite { return aFavourite }
            return a.end != b.end ? a.end > b.end : order(a, b)
        }
    }

    /// What the Now card shows: the most useful session on now (see `onNow`), else the next one
    /// to start. After the cutoff, the next one tomorrow or later.
    public static func hero(_ sessions: [Session], now: Date, favourites: Set<String> = []) -> Session? {
        if let first = onNow(sessions, now: now, favourites: favourites).first { return first }
        let from = Toronto.hour(now) < cutoffHour ? now : Day(now).end
        return sessions.filter { $0.start > now && $0.start >= from }.sorted(by: order).first
    }

    /// Sessions that start on `day`, optionally only some activities (any a session counts as),
    /// by start time.
    public static func sessions(_ sessions: [Session], on day: Day, activities: Set<Activity>? = nil) -> [Session] {
        let start = day.start, end = day.end
        return sessions.filter { s in
            s.start >= start && s.start < end && (activities.map { !$0.isDisjoint(with: s.activities) } ?? true)
        }.sorted(by: order)
    }

    public enum PartOfDay: String, CaseIterable, Sendable {
        case morning = "Morning", afternoon = "Afternoon", evening = "Evening"

        public init(_ date: Date) {
            let hour = Toronto.hour(date)
            self = hour < 12 ? .morning : hour < 17 ? .afternoon : .evening
        }
    }

    public static func grouped(_ sessions: [Session]) -> [(part: PartOfDay, sessions: [Session])] {
        PartOfDay.allCases.compactMap { part in
            let rows = sessions.filter { PartOfDay($0.start) == part }
            return rows.isEmpty ? nil : (part, rows)
        }
    }

    /// The days a schedule strip shows: today and the next `count - 1`.
    public static func days(from now: Date, count: Int = 7) -> [Day] {
        let today = Day(now)
        return (0..<count).map { today.adding(days: $0) }
    }

    /// The last day the feed has any session on; nil with none.
    public static func lastDay(_ sessions: [Session]) -> Day? {
        sessions.map(\.start).max().map(Day.init)
    }

    static func order(_ a: Session, _ b: Session) -> Bool {
        a.start != b.start ? a.start < b.start : a.id < b.id
    }
}
