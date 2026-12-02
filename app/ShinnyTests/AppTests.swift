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

    @Test func backgroundRefreshIsDeclared() {
        let ids = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String]
        #expect(ids == [BackgroundRefresh.identifier])
        let modes = Bundle.main.object(forInfoDictionaryKey: "UIBackgroundModes") as? [String]
        #expect(modes?.contains("fetch") == true)
    }

    @Test func testFlightNeedsNoExportQuestions() {
        #expect(Bundle.main.object(forInfoDictionaryKey: "ITSAppUsesNonExemptEncryption") as? Bool == false)
        #expect(Bundle.main.object(forInfoDictionaryKey: "NSCalendarsWriteOnlyAccessUsageDescription") != nil)
        #expect(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy") != nil)
    }
}
