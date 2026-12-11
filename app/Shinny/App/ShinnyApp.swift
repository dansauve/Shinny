import Horizon
import ShinnyKit
import SwiftUI

@main
struct ShinnyApp: App {
    @State private var store = AppEnvironment.makeStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootTabs()
                .environment(store)
                .horizonAccent(ShinnyTokens.accent)
                .tint(ShinnyTokens.accent.foreground)
                .task {
                    store.onRemindersNeedRebuild = { [store] in
                        Task { await AppEnvironment.reminders.rebuild(store) }
                    }
                    await store.start()
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        Task {
                            await store.refreshIfDue()
                            // Notifications may have just been turned on in Settings.
                            await AppEnvironment.reminders.rebuild(store)
                        }
                    }
                    if phase == .background { BackgroundRefresh.schedule() }
                }
                .onReceive(NotificationCenter.default.publisher(
                    for: NSUbiquitousKeyValueStore.didChangeExternallyNotification)) { _ in
                    store.reloadFavourites()
                }
        }
        .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) {
            await BackgroundRefresh.run(store, reminders: AppEnvironment.reminders)
        }
    }
}

/// How the app is put together: the live feed by default; the bundled sample on a frozen
/// Saturday morning with `-ShinnyDemo` (screenshots, compared with the mockup).
enum AppEnvironment {
    static let demoNow = FeedDecoding.parseDate("2026-12-12T09:40:00-05:00")!

    /// The one notification scheduler.
    static let reminders = ReminderService()

    static var isDemo: Bool { ProcessInfo.processInfo.arguments.contains("-ShinnyDemo") }
    static var isOfflineTest: Bool { ProcessInfo.processInfo.arguments.contains("-ShinnyOffline") }

    static var feedURL: URL {
        let raw = Bundle.main.object(forInfoDictionaryKey: "ShinnyFeedURL") as? String
        return raw.flatMap(URL.init(string:)) ?? URL(string: "https://dansauve.github.io/Shinny/v1/feed.json")!
    }

    static var sampleFeed: Feed? {
        guard let url = Bundle.main.url(forResource: "feed.sample", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? FeedDecoding.decode(data)
    }

    /// The demo's starred rinks, as in the mockup.
    static var demoStars: KeyValueStore {
        let stars = MemoryKeyValueStore()
        Favourites(personal: ["dorval-covered-rink", "beaconsfield-arena", "kirkland-arena"]).save(to: stars)
        return stars
    }

    static func makeStore() -> FeedStore {
        if isDemo {
            let now = demoNow
            return FeedStore(client: nil, store: demoStars, feed: sampleFeed, now: { now })
        }
        let loader: HTTPLoader = isOfflineTest ? OfflineLoader() : URLSession.shared
        let store = FeedStore(client: FeedClient(url: feedURL, loader: loader), store: UbiquitousKeyValueStore(),
                              localStore: UserDefaultsKeyValueStore())
        store.router = AppleMapsRouter()
        return store
    }
}

/// Reminder rules stay on this phone: notifications are per device.
final class UserDefaultsKeyValueStore: KeyValueStore, @unchecked Sendable {
    private let defaults = UserDefaults.standard
    func stringArray(forKey key: String) -> [String]? { defaults.stringArray(forKey: key) }
    func set(_ value: [String], forKey key: String) { defaults.set(value, forKey: key) }
}

/// Stands in for no network (`-ShinnyOffline`), to check the app runs from its cache.
struct OfflineLoader: HTTPLoader {
    func load(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        throw URLError(.notConnectedToInternet)
    }
}

extension FeedStore {
    /// A store over the bundled sample at the demo's frozen time, for previews.
    static var preview: FeedStore {
        let now = AppEnvironment.demoNow
        return FeedStore(client: nil, store: AppEnvironment.demoStars, feed: AppEnvironment.sampleFeed, now: { now })
    }
}
