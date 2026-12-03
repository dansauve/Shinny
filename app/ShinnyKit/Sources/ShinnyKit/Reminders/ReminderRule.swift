import Foundation

/// How long before a session to remind.
public enum LeadTime: Int, Codable, Sendable, CaseIterable, Hashable {
    case atStart = 0, min15 = 15, min30 = 30, hour1 = 60

    public var label: String {
        switch self {
        case .atStart: "At start"
        case .min15: "15 min"
        case .min30: "30 min"
        case .hour1: "1 hour"
        }
    }

    public var seconds: TimeInterval { TimeInterval(rawValue * 60) }
}

/// A slot in the week: a facility's activity on a weekday at a Toronto wall-clock time.
/// Weekly rules key on this, never on session ids, so a session renamed or re-read from a new
/// PDF keeps its reminder, and a holiday grid that drops the slot simply has no match.
public struct WeeklySlot: Codable, Sendable, Hashable {
    public var facilityId: String
    public var activity: Activity
    /// 1 = Sunday ... 7 = Saturday (Calendar's numbering).
    public var weekday: Int
    public var hour: Int
    public var minute: Int

    public init(facilityId: String, activity: Activity, weekday: Int, hour: Int, minute: Int) {
        self.facilityId = facilityId; self.activity = activity
        self.weekday = weekday; self.hour = hour; self.minute = minute
    }

    public init(_ session: Session) {
        let c = Toronto.calendar.dateComponents([.weekday, .hour, .minute], from: session.start)
        self.init(facilityId: session.facilityId, activity: session.activity,
                  weekday: c.weekday!, hour: c.hour!, minute: c.minute!)
    }

    public func matches(_ session: Session) -> Bool {
        let slot = WeeklySlot(session)
        return slot.facilityId == facilityId && session.activity.isSaved(as: activity)
            && slot.weekday == weekday && slot.hour == hour && slot.minute == minute
    }

    /// "Saturday", "Saturdays".
    public var weekdayName: String { Toronto.calendar.weekdaySymbols[weekday - 1] }
}

/// One session, remembered by its id and by its slot, so a session whose id changes (its title
/// was re-read) is found again rather than called cancelled.
public struct SessionRef: Codable, Sendable, Hashable {
    public var sessionId: String
    public var facilityId: String
    public var activity: Activity
    public var start: Date

    public init(sessionId: String, facilityId: String, activity: Activity, start: Date) {
        self.sessionId = sessionId; self.facilityId = facilityId; self.activity = activity; self.start = start
    }

    public init(_ session: Session) {
        self.init(sessionId: session.id, facilityId: session.facilityId, activity: session.activity, start: session.start)
    }

    /// The same session in a newer feed: same id, or same facility, activity and start.
    public func find(in sessions: [Session]) -> Session? {
        sessions.first { $0.id == sessionId }
            ?? sessions.first { $0.facilityId == facilityId && $0.activity.isSaved(as: activity) && $0.start == start }
    }
}

public struct ReminderRule: Codable, Sendable, Hashable, Identifiable {
    public enum Kind: Codable, Sendable, Hashable {
        case once(SessionRef)
        case weekly(WeeklySlot)
    }

    public var kind: Kind
    public var lead: LeadTime
    public var notifyIfCancelled: Bool

    public init(kind: Kind, lead: LeadTime = .min30, notifyIfCancelled: Bool = true) {
        self.kind = kind; self.lead = lead; self.notifyIfCancelled = notifyIfCancelled
    }

    /// Stable from what the rule is about, never from a weekly occurrence's session id.
    public var id: String {
        switch kind {
        case .once(let ref): "once|\(ref.facilityId)|\(ref.activity.rawValue)|\(Int(ref.start.timeIntervalSince1970))"
        case .weekly(let slot): "weekly|\(slot.facilityId)|\(slot.activity.rawValue)|\(slot.weekday)|\(slot.hour):\(slot.minute)"
        }
    }

    public var isWeekly: Bool { if case .weekly = kind { true } else { false } }

    /// Whether this rule covers `session`.
    public func covers(_ session: Session) -> Bool {
        switch kind {
        case .once(let ref): ref.sessionId == session.id
            || (ref.facilityId == session.facilityId && session.activity.isSaved(as: ref.activity) && ref.start == session.start)
        case .weekly(let slot): slot.matches(session)
        }
    }
}
