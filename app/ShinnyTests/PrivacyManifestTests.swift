import Foundation
import Testing

/// The privacy manifest is data no compiler checks, so its claims are pinned here: no tracking, no
/// data collected, and exactly the required-reason APIs the app calls, each with its reason. A new
/// one (a file's date, the disk's free space, the boot time) means this test and the manifest change
/// together, and App Store Connect's App Privacy answers with them.
struct PrivacyManifestTests {
    private func manifest() throws -> [String: Any] {
        let url = try #require(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil)
        return try #require(plist as? [String: Any])
    }

    @Test func shinnyDoesNotTrack() throws {
        let manifest = try manifest()
        #expect(manifest["NSPrivacyTracking"] as? Bool == false)
        #expect((manifest["NSPrivacyTrackingDomains"] as? [String])?.isEmpty == true)
    }

    /// "Collected" means sent somewhere the developer can reach. The feed is fetched anonymously;
    /// stars sync through the person's own iCloud; reminders and Home stay on the phone. Drives
    /// from Home are measured by Apple Maps through MapKit, Apple's service, not the developer's.
    @Test func shinnyCollectsNothing() throws {
        #expect((try manifest()["NSPrivacyCollectedDataTypes"] as? [Any])?.isEmpty == true)
    }

    @Test func theDeclaredAPIsAreTheOnesShinnyCalls() throws {
        let entries = try #require(try manifest()["NSPrivacyAccessedAPITypes"] as? [[String: Any]])
        var declared: [String: [String]] = [:]
        for entry in entries {
            let type = try #require(entry["NSPrivacyAccessedAPIType"] as? String)
            declared[type] = try #require(entry["NSPrivacyAccessedAPITypeReasons"] as? [String])
        }
        // UserDefaults, for the app's own defaults (reminder rules, Home): CA92.1.
        #expect(declared == ["NSPrivacyAccessedAPICategoryUserDefaults": ["CA92.1"]])
    }
}
