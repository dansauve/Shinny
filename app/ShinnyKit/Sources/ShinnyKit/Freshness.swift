import Foundation

/// What the app may say about a facility's live state, and how fresh it is.
public enum LiveStatus: Equatable, Sendable {
    /// The city publishes no status for this facility.
    case noLiveStatus
    /// A status, with its age judged against `now`.
    case known(Known)

    public struct Known: Equatable, Sendable {
        public var state: StatusState
        public var rawLabel: String?
        /// When the city says it last checked, else when the feed saw it.
        public var asOf: Date?
        /// Over 24 hours old, or kept from an earlier run because its source failed.
        public var isOld: Bool
        public var stale: Bool
        public var sourceId: String?
    }

    public static let oldAfter: TimeInterval = 24 * 3600

    public init(_ status: FacilityStatus?, now: Date) {
        guard let status else { self = .noLiveStatus; return }
        let asOf = status.cityUpdatedAt ?? status.observedAt
        let old = asOf.map { now.timeIntervalSince($0) > Self.oldAfter } ?? true
        self = .known(Known(state: status.state, rawLabel: status.rawLabel, asOf: asOf,
                            isOld: old || status.stale, stale: status.stale, sourceId: status.sourceId))
    }

    /// The tone the status pill takes. Old statuses are grey whatever they say.
    public var tone: StatusTone {
        switch self {
        case .noLiveStatus: return .none
        case .known(let k):
            if k.isOld { return .old }
            switch k.state {
            case .open, .good: return .open
            case .fair, .poor: return .fair
            case .closed: return .closed
            case .unknown: return .none
            }
        }
    }

    /// The pill's words. Always present, so colour is never the only signal.
    public var label: String {
        switch self {
        case .noLiveStatus: return "No live status"
        case .known(let k):
            switch k.state {
            case .open: return "Open"
            case .good: return "Good ice"
            case .fair: return "Fair ice"
            case .poor: return "Poor ice"
            case .closed: return "Closed"
            case .unknown: return k.rawLabel ?? "Unknown"
            }
        }
    }

    /// The line beside or under the pill: "checked 6 min ago", "Not updated since Mar 25",
    /// "No live status, check in person".
    public func freshnessLine(now: Date, site: String? = nil) -> String {
        switch self {
        case .noLiveStatus:
            return "No live status, check in person"
        case .known(let k):
            guard let asOf = k.asOf else { return "Not dated" }
            if k.isOld && now.timeIntervalSince(asOf) > Self.oldAfter {
                return "Not updated since \(Format.monthDay(asOf))"
            }
            var line = "Checked \(Format.ago(asOf, now: now))"
            if let site { line += " on \(site)" }
            if k.stale { line += ", city site unreachable" }
            return line
        }
    }
}

/// How old the feed itself is: when it was built, not when the phone last asked for it. The
/// phone can reach the server every few minutes while the builds behind it have stopped (a
/// failing build, an expired cron token), and then everything on screen is that old.
public enum FeedAge {
    /// Builds run every 30 minutes from 6:00 to 23:00 Toronto time, so the longest normal gap
    /// is the night, about 7 hours. Past this the feed is behind.
    public static let behindAfter: TimeInterval = 12 * 3600

    public static func isBehind(_ feed: Feed, now: Date) -> Bool {
        now.timeIntervalSince(feed.generatedAt) > behindAfter
    }

    /// "Updated 12 min ago", or when behind "Not updated since Dec 3".
    public static func line(_ feed: Feed, now: Date) -> String {
        isBehind(feed, now: now)
            ? "Not updated since \(Format.monthDay(feed.generatedAt))"
            : "Updated \(Format.ago(feed.generatedAt, now: now))"
    }
}

public enum StatusTone: Sendable, Equatable {
    case open, fair, closed, old, none
}

public enum Format {
    /// "just now", "6 min ago", "3 h ago", "2 days ago".
    public static func ago(_ date: Date, now: Date) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        let minutes = Int(seconds / 60)
        if minutes < 1 { return "just now" }
        if minutes < 60 { return "\(minutes) min ago" }
        let hours = minutes / 60
        if hours < 24 { return "\(hours) h ago" }
        let days = hours / 24
        return days == 1 ? "1 day ago" : "\(days) days ago"
    }

    /// "in 50 min", "in 1 h 50", "in 3 h".
    public static func until(_ date: Date, now: Date) -> String {
        let minutes = Int((date.timeIntervalSince(now) / 60).rounded(.up))
        if minutes <= 0 { return "now" }
        if minutes < 60 { return "in \(minutes) min" }
        let h = minutes / 60, m = minutes % 60
        return m == 0 ? "in \(h) h" : "in \(h) h \(m)"
    }

    public static func monthDay(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day().locale(locale).timeZone(Toronto.timeZone))
    }

    /// "Sat 9:00 AM" style pieces, all in Toronto time.
    public static func time(_ date: Date) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, timeZone: Toronto.timeZone)
        style.calendar = Toronto.calendar
        return date.formatted(style)
    }

    /// "9:00" without the AM/PM.
    public static func clock(_ date: Date) -> String {
        let c = Toronto.calendar.dateComponents([.hour, .minute], from: date)
        let h = (c.hour! + 11) % 12 + 1
        return String(format: "%d:%02d", h, c.minute!)
    }

    public static func ampm(_ date: Date) -> String { Toronto.hour(date) < 12 ? "AM" : "PM" }

    /// "9:00 – 11:00 AM", "11:30 AM – 12:50 PM".
    public static func range(_ start: Date, _ end: Date) -> String {
        if ampm(start) == ampm(end) { return "\(clock(start)) – \(clock(end)) \(ampm(end))" }
        return "\(clock(start)) \(ampm(start)) – \(clock(end)) \(ampm(end))"
    }

    /// The day before a time, so "next" can't be misread: "" today, "tomorrow ", "Tue " within
    /// the week, "Tue Dec 22 " further out (a bare "Tue" would read as this coming one).
    public static func dayPrefix(_ date: Date, now: Date) -> String {
        let offset = Toronto.calendar.dateComponents([.day], from: Day(now).start, to: Day(date).start).day ?? 0
        switch offset {
        case ...0: return ""
        case 1: return "tomorrow "
        case 2...6: return "\(weekday(date)) "
        default: return "\(weekday(date)) \(monthDay(date)) "
        }
    }

    public static func weekday(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).locale(locale).timeZone(Toronto.timeZone))
    }

    public static func longDay(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day().locale(locale).timeZone(Toronto.timeZone))
    }

    /// A day's name beside today: "Today", "Tomorrow", "Yesterday", "In 3 days", "4 days ago".
    public static func dayName(_ day: Day, today: Day) -> String {
        let offset = Toronto.calendar.dateComponents([.day], from: today.start, to: day.start).day ?? 0
        switch offset {
        case 0: return "Today"
        case 1: return "Tomorrow"
        case -1: return "Yesterday"
        case 2...: return "In \(offset) days"
        default: return "\(-offset) days ago"
        }
    }

    /// The date beside a day's name: in full on today ("Saturday, December 12"), short on
    /// another day ("Tue, Dec 15").
    public static func headerDate(_ day: Day, isToday: Bool) -> String {
        let style: Date.FormatStyle = isToday
            ? .dateTime.weekday(.wide).month(.wide).day()
            : .dateTime.weekday(.abbreviated).month(.abbreviated).day()
        return day.start.formatted(style.locale(locale).timeZone(Toronto.timeZone))
    }

    static let locale = Locale(identifier: "en_CA")
}

private extension Date.FormatStyle {
    func timeZone(_ zone: TimeZone) -> Self {
        var copy = self
        copy.timeZone = zone
        return copy
    }
}
