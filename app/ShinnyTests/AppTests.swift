import Foundation
import Testing
import ShinnyKit
@testable import Shinny

@MainActor
struct AppTests {
    @Test func theBundledSampleDecodes() throws {
        let feed = try #require(AppEnvironment.sampleFeed)
        #expect(feed.version == 1)
        #expect(!feed.sessions.isEmpty)
    }

    @Test func theFeedURLComesFromConfig() {
        #expect(AppEnvironment.feedURL.absoluteString == "https://dansauve.github.io/Shinny/v1/feed.json")
    }

    @Test func everyActivityHasItsOwnColour() {
        let colours = Activity.filterable.map { "\(ShinnyTokens.color($0))" }
        #expect(Set(colours).count == colours.count)
    }
}
