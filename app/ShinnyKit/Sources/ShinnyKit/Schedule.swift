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

    /// What the Now card shows: the earliest session on now (favourites win a tie), else the
    /// next one to start. After the cutoff, the next one tomorrow or later.
    public static func hero(_ sessions: [Session], now: Date, favourites: Set<String> = []) -> Session? {
        let on = inProgress(sessions, now: now)
        if let first = on.first {
            let tied = on.filter { $0.start == first.start }
            return tied.first { favourites.contains($0.facilityId) } ?? first
        }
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

    /// Whether a rink's schedule reaches `day`, given all its sessions in the feed. A day past
    /// the last one isn't "nothing on": the city hasn't posted it yet (Beaconsfield posts a week
    /// at a time, Pointe-Claire a month).
    public static func isPosted(_ day: Day, sessions: [Session]) -> Bool {
        guard let last = lastDay(sessions) else { return false }
        return day <= last
    }

    static func order(_ a: Session, _ b: Session) -> Bool {
        a.start != b.start ? a.start < b.start : a.id < b.id
    }
}
