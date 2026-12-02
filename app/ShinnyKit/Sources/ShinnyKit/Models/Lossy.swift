import Foundation

/// An array that drops elements it can't decode instead of failing the whole feed,
/// so one malformed session can't blank the app.
@propertyWrapper
public struct Lossy<Element: Codable & Sendable & Equatable>: Codable, Sendable, Equatable {
    public var wrappedValue: [Element]

    public init(wrappedValue: [Element] = []) { self.wrappedValue = wrappedValue }
    public init() { self.wrappedValue = [] }

    public init(from decoder: Decoder) throws {
        var container = try decoder.unkeyedContainer()
        var items: [Element] = []
        while !container.isAtEnd {
            if let item = try? container.decode(Element.self) {
                items.append(item)
            } else {
                _ = try? container.decode(Skip.self)
            }
        }
        wrappedValue = items
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.unkeyedContainer()
        try container.encode(contentsOf: wrappedValue)
    }

    private struct Skip: Decodable {}
}
