import Foundation

/// A string enum that never fails to decode: an unknown value becomes `fallback`.
/// The feed may grow new values before the app learns them.
public protocol LenientEnum: RawRepresentable, Codable, Sendable, Hashable, CaseIterable where RawValue == String {
    static var fallback: Self { get }
}

public extension LenientEnum {
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: raw) ?? Self.fallback
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public enum FacilityKind: String, LenientEnum {
    case arena, covered, outdoor, unknown
    public static let fallback = FacilityKind.unknown

    /// Arenas and the covered rink have scheduled sessions; outdoor rinks have a status.
    public var isIndoorLike: Bool { self == .arena || self == .covered }
}

public enum StatusState: String, LenientEnum {
    case open, closed, good, fair, poor, unknown
    public static let fallback = StatusState.unknown
}

public enum Activity: String, LenientEnum {
    case publicSkate = "public_skate"
    case familyHockey = "family_hockey"
    case shinny
    case stickPuck = "stick_puck"
    case ringette
    case other
    public static let fallback = Activity.other

    /// The activities the app filters on, in chip order.
    public static let filterable: [Activity] = [.publicSkate, .familyHockey, .shinny, .stickPuck, .ringette]

    public var label: String {
        switch self {
        case .publicSkate: "Public skate"
        case .familyHockey: "Family hockey"
        case .shinny: "Shinny"
        case .stickPuck: "Stick & puck"
        case .ringette: "Ringette"
        case .other: "Other"
        }
    }

    /// Whether a reminder saved with `stored` means this activity. Ringette sessions were once
    /// filed as `other`, so a reminder saved on one then still finds it.
    public func isSaved(as stored: Activity) -> Bool {
        self == stored || (self == .ringette && stored == .other)
    }
}

public enum SessionMethod: String, LenientEnum {
    case html, pdf, llm, rule, manual, unknown
    public static let fallback = SessionMethod.unknown

    /// Read from a PDF, by text extraction or by the model. The app shows a PDF badge.
    public var isFromPDF: Bool { self == .pdf || self == .llm }
}

public enum SourceKind: String, LenientEnum {
    case htmlStatus = "html-status"
    case htmlSchedule = "html-schedule"
    case pdfSchedule = "pdf-schedule"
    case rule
    case unknown
    public static let fallback = SourceKind.unknown
}
