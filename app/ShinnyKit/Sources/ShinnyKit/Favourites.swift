import Foundation

/// Where personal stars live. The app uses iCloud's key-value store; tests use memory.
public protocol KeyValueStore: AnyObject, Sendable {
    func stringArray(forKey key: String) -> [String]?
    func set(_ value: [String], forKey key: String)
}

public final class MemoryKeyValueStore: KeyValueStore, @unchecked Sendable {
    private var values: [String: [String]] = [:]
    private let lock = NSLock()
    public init() {}
    public func stringArray(forKey key: String) -> [String]? { lock.withLock { values[key] } }
    public func set(_ value: [String], forKey key: String) { lock.withLock { values[key] = value } }
}

#if canImport(Darwin)
/// Personal stars sync across one person's devices through iCloud.
public final class UbiquitousKeyValueStore: KeyValueStore, @unchecked Sendable {
    private let store = NSUbiquitousKeyValueStore.default
    public init() { store.synchronize() }
    public func stringArray(forKey key: String) -> [String]? { store.array(forKey: key) as? [String] }
    public func set(_ value: [String], forKey key: String) {
        store.set(value, forKey: key)
        store.synchronize()
    }
}
#endif

/// Personal stars: the rinks this person starred, in the order they starred them.
public struct Favourites: Sendable, Equatable {
    public var personal: [String]

    public init(personal: [String] = []) {
        self.personal = personal
    }

    public static let personalKey = "favourites.personal"

    public static func load(from store: KeyValueStore) -> Favourites {
        Favourites(personal: store.stringArray(forKey: personalKey) ?? [])
    }

    public func save(to store: KeyValueStore) {
        store.set(personal, forKey: Self.personalKey)
    }
}
