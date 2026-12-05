import Foundation

/// A point on the map, without MapKit, so the logic is testable on the Mac.
public struct Coordinate: Codable, Sendable, Hashable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    /// The West Island's middle, where the map opens when there's no Home.
    public static let westIsland = Coordinate(latitude: 45.462, longitude: -73.805)

    /// Great-circle distance in metres.
    public func distance(to other: Coordinate) -> Double {
        let r = 6_371_000.0
        let p1 = latitude * .pi / 180, p2 = other.latitude * .pi / 180
        let dp = (other.latitude - latitude) * .pi / 180, dl = (other.longitude - longitude) * .pi / 180
        let a = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
        return 2 * r * atan2(sqrt(a), sqrt(1 - a))
    }
}

public extension Facility {
    var coordinate: Coordinate? {
        guard let lat, let lng else { return nil }
        return Coordinate(latitude: lat, longitude: lng)
    }
}

/// What the map shows.
public enum MapLayer: String, CaseIterable, Sendable, Hashable {
    case all, openNow, arenas, outdoor

    public var label: String {
        switch self {
        case .all: "All"
        case .openNow: "Open now"
        case .arenas: "Arenas"
        case .outdoor: "Outdoor"
        }
    }
}

public enum MapLogic {
    /// Open now, as the Now screen sees it. A place with sessions today is open while one is on
    /// (for an arena or the covered rink, one of the five activities): a status of "open" or
    /// "good ice" is the season's, and holds at 11 PM too. A place with no sessions today goes
    /// by its fresh status. A fresh "closed" from the city always wins (the covered rink closes
    /// for rain).
    public static func isOpenNow(_ facility: Facility, status: LiveStatus, sessions: [Session], now: Date) -> Bool {
        if status.tone == .closed { return false }
        let today = Day(now)
        let todays = sessions.filter { $0.facilityId == facility.id && Day($0.start) == today }
        if todays.isEmpty { return status.tone == .open }
        return todays.contains { $0.isInProgress(at: now) && (!facility.kind.isIndoorLike || $0.activity != .other) }
    }

    /// The facilities a layer shows, those with coordinates only.
    public static func facilities(_ layer: MapLayer, facilities: [Facility], status: (String) -> LiveStatus,
                                  sessions: [Session], now: Date) -> [Facility] {
        facilities.filter { f in
            guard f.coordinate != nil else { return false }
            switch layer {
            case .all: return true
            case .arenas: return f.kind.isIndoorLike
            case .outdoor: return !f.kind.isIndoorLike
            case .openNow: return isOpenNow(f, status: status(f.id), sessions: sessions, now: now)
            }
        }
    }

    /// Facilities nearest `home` first, with their distance in metres.
    public static func closest(to home: Coordinate, facilities: [Facility], limit: Int = 8) -> [(facility: Facility, metres: Double)] {
        var pairs: [(facility: Facility, metres: Double)] = []
        for f in facilities {
            if let c = f.coordinate { pairs.append((f, home.distance(to: c))) }
        }
        pairs.sort { a, b in a.metres != b.metres ? a.metres < b.metres : a.facility.name < b.facility.name }
        return Array(pairs.prefix(limit))
    }

    /// "850 m", "2.1 km", "12 km".
    public static func distanceLabel(_ metres: Double) -> String {
        if metres < 1000 { return "\(Int((metres / 50).rounded()) * 50) m" }
        let km = metres / 1000
        return km < 10 ? String(format: "%.1f km", km) : "\(Int(km.rounded())) km"
    }
}

/// Home, set once in Settings, kept on this phone. No location permission.
public struct HomeStore: Sendable {
    let store: KeyValueStore
    public init(store: KeyValueStore) { self.store = store }
    static let key = "home.coordinate"

    public func load() -> Coordinate? {
        guard let parts = store.stringArray(forKey: Self.key), parts.count == 2,
              let lat = Double(parts[0]), let lng = Double(parts[1]) else { return nil }
        return Coordinate(latitude: lat, longitude: lng)
    }

    public func save(_ home: Coordinate?) {
        store.set(home.map { [String($0.latitude), String($0.longitude)] } ?? [], forKey: Self.key)
    }
}
