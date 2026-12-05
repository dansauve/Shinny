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

    /// How many places, nearest Home in a straight line, get measured by road. A drive is never
    /// shorter than the straight line, so this covers the closest by road with room to spare.
    public static let driveCandidates = 20

    /// When drives are measured for: the next 3 a.m. in Toronto. Apple Maps answers with the
    /// fastest route for the departure time, so asking for now lets a jam reorder the list: on
    /// Dec 5, 2026 a slow Boulevard Saint-Charles turned the 4.5 km drive from Beaconsfield
    /// Heights to Kirkland's Ecclestone Park into a 10 km loop on Highway 40. At 3 a.m. the
    /// roads are empty, so the answer is the usual way there, and the same every time.
    public static func quietDeparture(after now: Date) -> Date {
        Toronto.calendar.nextDate(after: now, matching: DateComponents(hour: 3, minute: 0, second: 0),
                                  matchingPolicy: .nextTime)!
    }

    /// Facilities nearest `home` first: by road where `drives` (metres by facility id) has the
    /// place, else in a straight line.
    public static func closest(to home: Coordinate, facilities: [Facility], drives: [String: Double] = [:],
                               limit: Int = 8) -> [NearbyFacility] {
        var near: [NearbyFacility] = []
        for f in facilities {
            guard let c = f.coordinate else { continue }
            if let road = drives[f.id] {
                near.append(NearbyFacility(facility: f, metres: road, byRoad: true))
            } else {
                near.append(NearbyFacility(facility: f, metres: home.distance(to: c), byRoad: false))
            }
        }
        near.sort { a, b in a.metres != b.metres ? a.metres < b.metres : a.facility.name < b.facility.name }
        return Array(near.prefix(limit))
    }

    /// "850 m", "2.1 km", "12 km".
    public static func distanceLabel(_ metres: Double) -> String {
        if metres < 1000 { return "\(Int((metres / 50).rounded()) * 50) m" }
        let km = metres / 1000
        return km < 10 ? String(format: "%.1f km", km) : "\(Int(km.rounded())) km"
    }
}

/// A place near Home and how far it is: by road once Apple Maps has measured it, else in a
/// straight line (before the first answer, or offline).
public struct NearbyFacility: Sendable {
    public let facility: Facility
    public let metres: Double
    public let byRoad: Bool

    public init(facility: Facility, metres: Double, byRoad: Bool) {
        self.facility = facility
        self.metres = metres
        self.byRoad = byRoad
    }
}

/// Measures the drive between two points, leaving at `departing` (`MapLogic.quietDeparture`).
/// The app's is Apple Maps (MapKit); tests use a fake.
@MainActor
public protocol DrivingRouter {
    func drivingMetres(from: Coordinate, to: Coordinate, departing: Date) async throws -> Double
}

/// Drives from Home, in metres, kept on this phone so each place is measured once per Home.
/// Keyed by both ends: a new Home, or a place whose coordinates move in the feed, is measured again.
public struct DriveStore: Sendable {
    let store: KeyValueStore
    public init(store: KeyValueStore) { self.store = store }
    static let key = "home.drives.quiet"
    /// Drives measured in live traffic (before Dec 2026). Never read; emptied on the next save.
    static let retiredKeys = ["home.drives"]

    public static func key(from: Coordinate, to: Coordinate) -> String {
        String(format: "%.5f,%.5f|%.5f,%.5f", from.latitude, from.longitude, to.latitude, to.longitude)
    }

    public func load() -> [String: Double] {
        var drives: [String: Double] = [:]
        for entry in store.stringArray(forKey: Self.key) ?? [] {
            let parts = entry.split(separator: "=")
            if parts.count == 2, let metres = Double(parts[1]) { drives[String(parts[0])] = metres }
        }
        return drives
    }

    /// Saves the drives from `home` only: the old Home's are dropped.
    public func save(_ drives: [String: Double], home: Coordinate?) {
        for old in Self.retiredKeys where store.stringArray(forKey: old)?.isEmpty == false { store.set([], forKey: old) }
        guard let home else { store.set([], forKey: Self.key); return }
        let prefix = Self.key(from: home, to: home).split(separator: "|")[0] + "|"
        store.set(drives.filter { $0.key.hasPrefix(prefix) }.sorted { $0.key < $1.key }.map { "\($0.key)=\(Int($0.value.rounded()))" },
                  forKey: Self.key)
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
