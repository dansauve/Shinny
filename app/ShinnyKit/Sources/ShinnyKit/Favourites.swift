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

/// Personal stars plus the family's favourites from the feed. A family favourite can't be
/// unstarred, only hidden on this phone.
public struct Favourites: Sendable, Equatable {
    public var personal: [String]
    public var hiddenFamily: Set<String>

    public init(personal: [String] = [], hiddenFamily: Set<String> = []) {
        self.personal = personal
        self.hiddenFamily = hiddenFamily
    }

    /// Family first (in the feed's order), then personal stars, without repeats.
    public func merged(family: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for id in family where !hiddenFamily.contains(id) && seen.insert(id).inserted { out.append(id) }
        for id in personal where seen.insert(id).inserted { out.append(id) }
        return out
    }

    public static let personalKey = "favourites.personal"
    public static let hiddenKey = "favourites.hiddenFamily"

    public static func load(from store: KeyValueStore) -> Favourites {
        Favourites(personal: store.stringArray(forKey: personalKey) ?? [],
                   hiddenFamily: Set(store.stringArray(forKey: hiddenKey) ?? []))
    }

    public func save(to store: KeyValueStore) {
        store.set(personal, forKey: Self.personalKey)
        store.set(hiddenFamily.sorted(), forKey: Self.hiddenKey)
    }
}
