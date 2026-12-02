import Foundation
@testable import ShinnyKit

enum Fixtures {
    /// docs/feed.sample.json, the contract by example, read where it lives.
    static var sampleURL: URL {
        URL(filePath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "docs/feed.sample.json")
    }

    static var liveURL: URL {
        Bundle.module.url(forResource: "Resources/feed.live-2026-12-02", withExtension: "json")!
    }

    static func sample() throws -> Feed { try FeedDecoding.decode(Data(contentsOf: sampleURL)) }
    static func live() throws -> Feed { try FeedDecoding.decode(Data(contentsOf: liveURL)) }
}

/// "2026-12-12 09:30" in Toronto.
func toronto(_ text: String) -> Date {
    let parts = text.split(whereSeparator: { $0 == "-" || $0 == " " || $0 == ":" }).compactMap { Int($0) }
    return Toronto.calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2],
                                                      hour: parts[3], minute: parts[4]))!
}

func session(_ id: String, _ start: String, _ end: String, facility: String = "dorval-covered-rink",
             activity: Activity = .publicSkate) -> Session {
    Session(id: id, facilityId: facility, activity: activity, title: activity.label,
            start: toronto(start), end: toronto(end))
}

struct Frozen: Sendable { let date: Date; var now: @Sendable () -> Date { { date } } }
