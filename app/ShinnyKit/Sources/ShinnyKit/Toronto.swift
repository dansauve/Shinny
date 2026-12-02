import Foundation

/// The rinks' time zone. Everything the app shows is in it, wherever the phone is.
public enum Toronto {
    public static let timeZone = TimeZone(identifier: "America/Toronto")!

    public static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = Locale(identifier: "en_CA")
        return calendar
    }()

    public static func startOfDay(_ date: Date) -> Date { calendar.startOfDay(for: date) }

    public static func hour(_ date: Date) -> Int { calendar.component(.hour, from: date) }
}

/// A calendar day in Toronto ("2026-12-21"), as the feed writes validFrom / validTo / notice dates.
public struct Day: Codable, Sendable, Hashable, Comparable, CustomStringConvertible {
    public var year: Int
    public var month: Int
    public var day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year; self.month = month; self.day = day
    }

    public init(_ date: Date) {
        let c = Toronto.calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: c.year!, month: c.month!, day: c.day!)
    }

    public init?(string: String) {
        let parts = string.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        self.init(year: parts[0], month: parts[1], day: parts[2])
    }

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        guard let day = Day(string: raw) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Bad day \(raw)"))
        }
        self = day
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(description)
    }

    public var description: String { String(format: "%04d-%02d-%02d", year, month, day) }

    /// Midnight at the start of this day in Toronto.
    public var start: Date {
        Toronto.calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    /// Midnight at the start of the next day in Toronto (23 or 25 hours later on DST days).
    public var end: Date { adding(days: 1).start }

    public func adding(days: Int) -> Day {
        Day(Toronto.calendar.date(byAdding: .day, value: days, to: start)!)
    }

    public static func < (a: Day, b: Day) -> Bool {
        (a.year, a.month, a.day) < (b.year, b.month, b.day)
    }
}
