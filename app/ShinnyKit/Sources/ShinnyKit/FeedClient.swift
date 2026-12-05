import Foundation

/// The one network call the app makes. A protocol so tests never touch the network.
public protocol HTTPLoader: Sendable {
    func load(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

extension URLSession: HTTPLoader {
    public func load(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }
}

/// The feed on disk in Application Support, with the ETag it came with.
public struct FeedCache: Sendable {
    public let directory: URL

    public init(directory: URL) { self.directory = directory }

    public static func applicationSupport() -> FeedCache {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return FeedCache(directory: base.appending(path: "Shinny", directoryHint: .isDirectory))
    }

    var feedURL: URL { directory.appending(path: "feed.json") }
    var metaURL: URL { directory.appending(path: "feed.meta.json") }

    public struct Meta: Codable, Sendable, Equatable {
        public var etag: String?
        public var fetchedAt: Date
    }

    public func read() -> (feed: Feed, meta: Meta)? {
        guard let data = try? Data(contentsOf: feedURL), let feed = try? FeedDecoding.decode(data) else { return nil }
        let meta = (try? Data(contentsOf: metaURL)).flatMap { try? FeedDecoding.decoder().decode(Meta.self, from: $0) }
        return (feed, meta ?? Meta(etag: nil, fetchedAt: feed.generatedAt))
    }

    public func write(data: Data, meta: Meta) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: feedURL, options: .atomic)
        try FeedDecoding.encoder().encode(meta).write(to: metaURL, options: .atomic)
    }

    public func touch(meta: Meta) {
        try? FeedDecoding.encoder().encode(meta).write(to: metaURL, options: .atomic)
    }
}

/// Fetches feed.json with If-None-Match and keeps the last good copy on disk.
/// Always answers with something when a copy exists, so the app works offline.
public actor FeedClient {
    public enum Origin: Sendable, Equatable {
        /// A new feed from the network.
        case network
        /// The server said it hasn't changed (304).
        case notModified
        /// The network failed; this is the copy on disk.
        case cacheOffline
    }

    public struct Result: Sendable {
        public var feed: Feed
        public var origin: Origin
        /// When the app last heard from the server about this feed.
        public var checkedAt: Date
    }

    public enum FeedError: Error, Equatable {
        case noFeedYet
        case unsupportedVersion(Int)
        case http(Int)
    }

    let url: URL
    let loader: HTTPLoader
    let cache: FeedCache
    let now: @Sendable () -> Date

    public init(url: URL, loader: HTTPLoader = URLSession.shared, cache: FeedCache = .applicationSupport(),
                now: @escaping @Sendable () -> Date = { Date() }) {
        self.url = url
        self.loader = loader
        self.cache = cache
        self.now = now
    }

    /// The copy on disk, if any, without touching the network.
    public func cached() -> Result? {
        cache.read().map { Result(feed: $0.feed, origin: .cacheOffline, checkedAt: $0.meta.fetchedAt) }
    }

    public func refresh() async throws -> Result {
        let stored = cache.read()
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        if let etag = stored?.meta.etag { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }

        do {
            let (data, response) = try await loader.load(request)
            switch response.statusCode {
            case 304:
                guard let stored else { throw FeedError.noFeedYet }
                let meta = FeedCache.Meta(etag: stored.meta.etag, fetchedAt: now())
                cache.touch(meta: meta)
                return Result(feed: stored.feed, origin: .notModified, checkedAt: meta.fetchedAt)
            case 200:
                let feed = try FeedDecoding.decode(data)
                guard feed.version == Feed.supportedVersion else { throw FeedError.unsupportedVersion(feed.version) }
                // Pages' CDN caches per edge, so one can still hand out an older copy than the one
                // on disk. Never step back: old sessions would return and new ones vanish, which
                // reminders would announce as cancelled.
                if let stored, feed.generatedAt < stored.feed.generatedAt {
                    let meta = FeedCache.Meta(etag: stored.meta.etag, fetchedAt: now())
                    cache.touch(meta: meta)
                    return Result(feed: stored.feed, origin: .notModified, checkedAt: meta.fetchedAt)
                }
                let meta = FeedCache.Meta(etag: response.value(forHTTPHeaderField: "ETag"), fetchedAt: now())
                try? cache.write(data: data, meta: meta)
                return Result(feed: feed, origin: .network, checkedAt: meta.fetchedAt)
            default:
                throw FeedError.http(response.statusCode)
            }
        } catch {
            if let stored {
                return Result(feed: stored.feed, origin: .cacheOffline, checkedAt: stored.meta.fetchedAt)
            }
            throw error
        }
    }
}
