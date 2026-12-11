import Foundation

/// feed.v1, as published by `feed/`. Every field the schema marks optional, or that a
/// newer feed might drop, is optional here. Unknown fields are ignored.
public struct Feed: Codable, Sendable, Equatable {
    public var version: Int
    public var generatedAt: Date
    public var timezone: String?
    @Lossy public var sources: [Source]
    @Lossy public var facilities: [Facility]
    @Lossy public var status: [FacilityStatus]
    @Lossy public var sessions: [Session]
    @Lossy public var notices: [Notice]

    public init(
        version: Int = 1, generatedAt: Date, timezone: String? = "America/Toronto",
        sources: [Source] = [], facilities: [Facility] = [], status: [FacilityStatus] = [],
        sessions: [Session] = [], notices: [Notice] = []
    ) {
        self.version = version
        self.generatedAt = generatedAt
        self.timezone = timezone
        self.sources = sources
        self.facilities = facilities
        self.status = status
        self.sessions = sessions
        self.notices = notices
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        generatedAt = try c.decode(Date.self, forKey: .generatedAt)
        timezone = try c.decodeIfPresent(String.self, forKey: .timezone)
        _sources = try c.decodeIfPresent(Lossy<Source>.self, forKey: .sources) ?? Lossy()
        _facilities = try c.decodeIfPresent(Lossy<Facility>.self, forKey: .facilities) ?? Lossy()
        _status = try c.decodeIfPresent(Lossy<FacilityStatus>.self, forKey: .status) ?? Lossy()
        _sessions = try c.decodeIfPresent(Lossy<Session>.self, forKey: .sessions) ?? Lossy()
        _notices = try c.decodeIfPresent(Lossy<Notice>.self, forKey: .notices) ?? Lossy()
    }

    enum CodingKeys: String, CodingKey {
        case version, generatedAt, timezone, sources, facilities, status, sessions, notices
    }

    /// The only version this app reads.
    public static let supportedVersion = 1
}

public struct Source: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var url: URL?
    public var kind: SourceKind
    public var ok: Bool
    public var fetchedAt: Date?
    public var lastSuccessAt: Date?
    public var error: String?
    public var validFrom: Day?
    public var validTo: Day?
    public var sha256: String?

    public init(id: String, url: URL? = nil, kind: SourceKind = .unknown, ok: Bool = true,
                fetchedAt: Date? = nil, lastSuccessAt: Date? = nil, error: String? = nil,
                validFrom: Day? = nil, validTo: Day? = nil, sha256: String? = nil) {
        self.id = id; self.url = url; self.kind = kind; self.ok = ok
        self.fetchedAt = fetchedAt; self.lastSuccessAt = lastSuccessAt; self.error = error
        self.validFrom = validFrom; self.validTo = validTo; self.sha256 = sha256
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        url = c.lenientURL(.url)
        kind = (try? c.decodeIfPresent(SourceKind.self, forKey: .kind)) ?? .unknown
        ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? true
        fetchedAt = try? c.decodeIfPresent(Date.self, forKey: .fetchedAt)
        lastSuccessAt = try? c.decodeIfPresent(Date.self, forKey: .lastSuccessAt)
        error = try? c.decodeIfPresent(String.self, forKey: .error)
        validFrom = try? c.decodeIfPresent(Day.self, forKey: .validFrom)
        validTo = try? c.decodeIfPresent(Day.self, forKey: .validTo)
        sha256 = try? c.decodeIfPresent(String.self, forKey: .sha256)
    }

    enum CodingKeys: String, CodingKey {
        case id, url, kind, ok, fetchedAt, lastSuccessAt, error, validFrom, validTo, sha256
    }

    /// The host people would recognise, without "www." ("ville.dorval.qc.ca").
    public var siteName: String? {
        guard let host = url?.host() else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

public struct Facility: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: String
    public var name: String
    public var city: String
    public var kind: FacilityKind
    public var lat: Double?
    public var lng: Double?
    public var address: String?
    public var links: Links

    public struct Links: Codable, Sendable, Equatable, Hashable {
        public var cityPage: URL?
        public var rules: [URL]

        public init(cityPage: URL? = nil, rules: [URL] = []) {
            self.cityPage = cityPage; self.rules = rules
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            cityPage = c.lenientURL(.cityPage)
            let raw = (try? c.decodeIfPresent([String].self, forKey: .rules)) ?? []
            rules = raw.compactMap(URL.web)
        }
    }

    public init(id: String, name: String, city: String, kind: FacilityKind,
                lat: Double? = nil, lng: Double? = nil, address: String? = nil, links: Links = Links()) {
        self.id = id; self.name = name; self.city = city; self.kind = kind
        self.lat = lat; self.lng = lng; self.address = address; self.links = links
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        city = (try? c.decodeIfPresent(String.self, forKey: .city)) ?? ""
        kind = (try? c.decodeIfPresent(FacilityKind.self, forKey: .kind)) ?? .unknown
        lat = try? c.decodeIfPresent(Double.self, forKey: .lat)
        lng = try? c.decodeIfPresent(Double.self, forKey: .lng)
        address = try? c.decodeIfPresent(String.self, forKey: .address)
        links = (try? c.decodeIfPresent(Links.self, forKey: .links)) ?? Links()
    }

    enum CodingKeys: String, CodingKey { case id, name, city, kind, lat, lng, address, links }

    /// "Dorval", "Pointe-Claire", "DDO", "Pierrefonds-Roxboro" from the feed's city id.
    public var cityName: String { CityNames.name(for: city) }
}

public enum CityNames {
    static let known: [String: String] = [
        "ddo": "DDO", "dorval": "Dorval", "beaconsfield": "Beaconsfield", "kirkland": "Kirkland",
        "pointe-claire": "Pointe-Claire", "pierrefonds-roxboro": "Pierrefonds-Roxboro",
        "ile-bizard": "L'Île-Bizard", "sainte-anne-de-bellevue": "Sainte-Anne-de-Bellevue",
        "baie-durfe": "Baie-D'Urfé",
    ]

    public static func name(for id: String) -> String {
        if let name = known[id] { return name }
        return id.split(separator: "-").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: "-")
    }
}

public struct FacilityStatus: Codable, Sendable, Equatable {
    public var facilityId: String
    public var state: StatusState
    public var rawLabel: String?
    public var cityUpdatedAt: Date?
    public var observedAt: Date?
    public var sourceId: String?
    public var stale: Bool

    public init(facilityId: String, state: StatusState, rawLabel: String? = nil, cityUpdatedAt: Date? = nil,
                observedAt: Date? = nil, sourceId: String? = nil, stale: Bool = false) {
        self.facilityId = facilityId; self.state = state; self.rawLabel = rawLabel
        self.cityUpdatedAt = cityUpdatedAt; self.observedAt = observedAt; self.sourceId = sourceId; self.stale = stale
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        facilityId = try c.decode(String.self, forKey: .facilityId)
        state = (try? c.decodeIfPresent(StatusState.self, forKey: .state)) ?? .unknown
        rawLabel = try? c.decodeIfPresent(String.self, forKey: .rawLabel)
        cityUpdatedAt = try? c.decodeIfPresent(Date.self, forKey: .cityUpdatedAt)
        observedAt = try? c.decodeIfPresent(Date.self, forKey: .observedAt)
        sourceId = try? c.decodeIfPresent(String.self, forKey: .sourceId)
        stale = (try? c.decodeIfPresent(Bool.self, forKey: .stale)) ?? false
    }

    enum CodingKeys: String, CodingKey { case facilityId, state, rawLabel, cityUpdatedAt, observedAt, sourceId, stale }
}

public struct Session: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: String
    public var facilityId: String
    public var activity: Activity
    public var title: String
    public var rawLabel: String?
    public var ageMin: Int?
    public var ageMax: Int?
    public var start: Date
    public var end: Date
    public var sourceId: String?
    public var method: SessionMethod
    public var stale: Bool
    public var registration: Bool
    /// Where the city says to sign up, for a session that needs it: its own form (Beaconsfield's
    /// Amilia program, Kirkland's AccèsCité). Nil when the feed links none.
    public var registrationURL: URL?
    /// Other activities the session also counts as: a "mini shinny / ringette" is shinny and ringette.
    public var alsoActivities: [Activity]

    public init(id: String, facilityId: String, activity: Activity, title: String, rawLabel: String? = nil,
                ageMin: Int? = nil, ageMax: Int? = nil, start: Date, end: Date, sourceId: String? = nil,
                method: SessionMethod = .html, stale: Bool = false, registration: Bool = false,
                registrationURL: URL? = nil, alsoActivities: [Activity] = []) {
        self.id = id; self.facilityId = facilityId; self.activity = activity; self.title = title
        self.rawLabel = rawLabel; self.ageMin = ageMin; self.ageMax = ageMax; self.start = start; self.end = end
        self.sourceId = sourceId; self.method = method; self.stale = stale; self.registration = registration
        self.registrationURL = registrationURL; self.alsoActivities = alsoActivities
    }

    /// Its activity first, then the ones it also counts as.
    public var activities: [Activity] {
        [activity] + alsoActivities.filter { $0 != activity }
    }

    /// "Shinny · Ringette".
    public var activitiesLabel: String { activities.map(\.label).joined(separator: " · ") }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        facilityId = try c.decode(String.self, forKey: .facilityId)
        activity = (try? c.decodeIfPresent(Activity.self, forKey: .activity)) ?? .other
        title = try c.decode(String.self, forKey: .title)
        rawLabel = try? c.decodeIfPresent(String.self, forKey: .rawLabel)
        ageMin = try? c.decodeIfPresent(Int.self, forKey: .ageMin)
        ageMax = try? c.decodeIfPresent(Int.self, forKey: .ageMax)
        start = try c.decode(Date.self, forKey: .start)
        end = try c.decode(Date.self, forKey: .end)
        sourceId = try? c.decodeIfPresent(String.self, forKey: .sourceId)
        method = (try? c.decodeIfPresent(SessionMethod.self, forKey: .method)) ?? .unknown
        stale = (try? c.decodeIfPresent(Bool.self, forKey: .stale)) ?? false
        registration = (try? c.decodeIfPresent(Bool.self, forKey: .registration)) ?? false
        registrationURL = c.lenientURL(.registrationURL)
        // An activity this app doesn't know yet is left out rather than shown as "other".
        let also = (try? c.decodeIfPresent([String].self, forKey: .alsoActivities)) ?? []
        var seen: Set<Activity> = [activity]
        alsoActivities = also.compactMap { Activity(rawValue: $0) }.filter { $0 != .other && seen.insert($0).inserted }
    }

    enum CodingKeys: String, CodingKey {
        case id, facilityId, activity, title, rawLabel, ageMin, ageMax, start, end, sourceId, method, stale, registration
        case registrationURL = "registrationUrl"
        case alsoActivities
    }

    public func isInProgress(at now: Date) -> Bool { start <= now && now < end }

    /// Where to sign up for a session that needs it, while that can still matter (before it
    /// starts): the city's form when the feed links one, else `fallback`, the rink's city page,
    /// which says how. Nil for a session that needs no sign-up, or once it has started.
    public func signUpLink(fallback: URL?, at now: Date) -> URL? {
        guard registration, now < start else { return nil }
        return registrationURL ?? fallback
    }

    /// 0...1 through the session at `now`.
    public func progress(at now: Date) -> Double {
        let total = end.timeIntervalSince(start)
        guard total > 0 else { return 0 }
        return min(1, max(0, now.timeIntervalSince(start) / total))
    }
}

public struct Notice: Codable, Sendable, Equatable, Hashable {
    public var facilityId: String
    public var text: String
    public var from: Day?
    public var to: Day?
    public var url: URL?

    public init(facilityId: String, text: String, from: Day? = nil, to: Day? = nil, url: URL? = nil) {
        self.facilityId = facilityId; self.text = text; self.from = from; self.to = to; self.url = url
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        facilityId = try c.decode(String.self, forKey: .facilityId)
        text = try c.decode(String.self, forKey: .text)
        from = try? c.decodeIfPresent(Day.self, forKey: .from)
        to = try? c.decodeIfPresent(Day.self, forKey: .to)
        url = c.lenientURL(.url)
    }

    enum CodingKeys: String, CodingKey { case facilityId, text, from, to, url }

    /// True when the notice overlaps the days `first...last`. Notices with no dates always apply.
    public func overlaps(_ first: Day, _ last: Day) -> Bool {
        if let from, from > last { return false }
        if let to, to < first { return false }
        return true
    }
}

extension KeyedDecodingContainer {
    func lenientURL(_ key: Key) -> URL? {
        guard let raw = try? decodeIfPresent(String.self, forKey: key) else { return nil }
        return URL.web(raw)
    }
}

extension URL {
    /// An http(s) link with a host, or nil. Feed links open from a tap, so another scheme
    /// (tel:, an app's own) is dropped rather than handed to the system.
    static func web(_ raw: String) -> URL? {
        guard let url = URL(string: raw), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host() != nil else { return nil }
        return url
    }
}
