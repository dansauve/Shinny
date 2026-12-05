import Foundation

/// A local notification to schedule.
public struct PlannedReminder: Codable, Sendable, Hashable, Identifiable {
    /// Stable across rebuilds: the rule and the session's start.
    public var id: String
    public var ruleId: String
    public var fireDate: Date
    public var title: String
    public var body: String
    public var session: SessionRef
    public var notifyIfCancelled: Bool
}

/// A reminded session that's gone from the feed.
public struct Cancellation: Sendable, Hashable {
    public var title: String
    public var body: String
    public var session: SessionRef
}

public enum ReminderPlanner {
    /// iOS keeps at most 64 pending local notifications per app.
    public static let limit = 64
    /// The feed covers today and the next 14 days.
    public static let horizon: TimeInterval = 15 * 24 * 3600

    /// Expands rules against the feed's sessions: nearest first, at most `limit`, none in the
    /// past. A session two rules cover gets one reminder, the earliest.
    public static func plan(rules: [ReminderRule], sessions: [Session], facilities: [Facility] = [],
                            now: Date, limit: Int = limit) -> [PlannedReminder] {
        let names = Dictionary(facilities.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        var bySession: [String: PlannedReminder] = [:]
        for session in sessions where session.start > now && session.start.timeIntervalSince(now) <= horizon {
            for rule in rules where rule.covers(session) {
                let fire = session.start.addingTimeInterval(-rule.lead.seconds)
                guard fire > now else { continue }
                let planned = PlannedReminder(
                    id: "\(rule.id)@\(Int(session.start.timeIntervalSince1970))",
                    ruleId: rule.id, fireDate: fire,
                    title: title(session, lead: rule.lead),
                    body: "\(names[session.facilityId] ?? "The rink"), \(Format.range(session.start, session.end))",
                    session: SessionRef(session), notifyIfCancelled: rule.notifyIfCancelled)
                if let existing = bySession[session.id], existing.fireDate <= fire {
                    if planned.notifyIfCancelled && !existing.notifyIfCancelled { bySession[session.id]?.notifyIfCancelled = true }
                    continue
                }
                bySession[session.id] = planned
            }
        }
        return bySession.values.sorted { $0.fireDate != $1.fireDate ? $0.fireDate < $1.fireDate : $0.id < $1.id }
            .prefix(limit).map { $0 }
    }

    /// The occurrences planned last time, with "tell me if it's cancelled" on, that are still
    /// ahead but no longer in the feed. A rink whose live status is stale is left out: the feed
    /// couldn't read its city page, and sessions published only while a rink is open (Holleuffer,
    /// Dorval's outdoor hours) drop out with it without being cancelled. See `unconfirmed`.
    public static func cancellations(previous: [PlannedReminder], sessions: [Session],
                                     facilities: [Facility] = [], status: [FacilityStatus] = [],
                                     now: Date) -> [Cancellation] {
        let names = Dictionary(facilities.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let unsure = staleFacilities(status)
        var seen = Set<SessionRef>()
        return missing(previous, sessions: sessions, now: now).compactMap { p in
            guard !unsure.contains(p.session.facilityId), seen.insert(p.session).inserted else { return nil }
            let name = names[p.session.facilityId] ?? "the rink"
            return Cancellation(
                title: "Cancelled: \(p.session.activity.label)",
                body: "\(name), \(Format.weekday(p.session.start)) \(Format.clock(p.session.start)) \(Format.ampm(p.session.start)) is no longer on the city's schedule.",
                session: p.session)
        }
    }

    /// Missing occurrences not called cancelled because their rink's status is stale. Kept
    /// with the next plan, so a later feed either brings the session back or, its rink's status
    /// fresh again, confirms the cancellation.
    public static func unconfirmed(previous: [PlannedReminder], sessions: [Session],
                                   status: [FacilityStatus], now: Date) -> [PlannedReminder] {
        let unsure = staleFacilities(status)
        return missing(previous, sessions: sessions, now: now).filter { unsure.contains($0.session.facilityId) }
    }

    static func missing(_ previous: [PlannedReminder], sessions: [Session], now: Date) -> [PlannedReminder] {
        previous.filter { $0.notifyIfCancelled && $0.session.start > now && $0.session.find(in: sessions) == nil }
    }

    static func staleFacilities(_ status: [FacilityStatus]) -> Set<String> {
        Set(status.filter(\.stale).map(\.facilityId))
    }

    static func title(_ session: Session, lead: LeadTime) -> String {
        lead == .atStart ? "\(session.title) starts now" : "\(session.title) in \(lead.label)"
    }
}

public enum ShareText {
    /// "Family Hockey at Dorval Covered Rink, Sat 9:00. Who's in?"
    public static func make(_ session: Session, facility: Facility?) -> String {
        "\(session.title) at \(facility?.name ?? "the rink"), \(Format.weekday(session.start)) \(Format.clock(session.start)). Who's in?"
    }
}

/// Rules and what was planned last time, on this phone.
public struct ReminderStore: Sendable {
    let store: KeyValueStore
    public init(store: KeyValueStore) { self.store = store }

    static let rulesKey = "reminders.rules"
    static let plannedKey = "reminders.planned"

    public func rules() -> [ReminderRule] { read(Self.rulesKey) ?? [] }
    public func save(rules: [ReminderRule]) { write(rules, Self.rulesKey) }
    public func planned() -> [PlannedReminder] { read(Self.plannedKey) ?? [] }
    public func save(planned: [PlannedReminder]) { write(planned, Self.plannedKey) }

    private func read<T: Decodable>(_ key: String) -> T? {
        guard let raw = store.stringArray(forKey: key)?.first, let data = raw.data(using: .utf8) else { return nil }
        return try? FeedDecoding.decoder().decode(T.self, from: data)
    }

    private func write<T: Encodable>(_ value: T, _ key: String) {
        guard let data = try? FeedDecoding.encoder().encode(value), let text = String(data: data, encoding: .utf8) else { return }
        store.set([text], forKey: key)
    }
}
