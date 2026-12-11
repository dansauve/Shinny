import Foundation
import Testing
@testable import ShinnyKit

/// Sessions that need online sign-up, and where their Sign-up button goes.
@Suite struct SignUpTests {
    static let amilia = URL(string: "https://app.amilia.com/store/en/loisirs-ville-de-beaconsfield/shop/programs/137436")!
    static let cityPage = URL(string: "https://www.beaconsfield.ca/en/culture-and-leisure/leisure-and-community-life/public-activities-schedule")!

    @Test func decodesTheSignUpLink() throws {
        let feed = try Fixtures.sample()
        let mini = try #require(feed.sessions.first { $0.id == "f2a6c3" })
        #expect(mini.registration && mini.registrationURL == Self.amilia)
        // Needs sign-up, but the feed links no form.
        let junior = try #require(feed.sessions.first { $0.id == "b9d410" })
        #expect(junior.registration && junior.registrationURL == nil)
        #expect(!feed.sessions.contains { !$0.registration && $0.registrationURL != nil })
    }

    @Test func aBadLinkIsDroppedNotFatal() throws {
        let json = """
        {"id": "x", "facilityId": "beaconsfield-arena", "title": "Shinny",
         "start": "2026-12-12T11:30:00-05:00", "end": "2026-12-12T12:50:00-05:00",
         "registration": true, "registrationUrl": "javascript:alert(1)"}
        """
        let session = try FeedDecoding.decoder().decode(Session.self, from: Data(json.utf8))
        #expect(session.registration && session.registrationURL == nil)
    }

    @Test func keepsTheLinkThroughTheCache() throws {
        let feed = try Fixtures.sample()
        let again = try FeedDecoding.decode(FeedDecoding.encoder().encode(feed))
        #expect(again.sessions.first { $0.id == "f2a6c3" }?.registrationURL == Self.amilia)
    }

    @Test func linksTheFormUntilTheSessionStarts() {
        var s = session("s", "2026-12-12 11:30", "2026-12-12 12:50", facility: "beaconsfield-arena", activity: .shinny)
        s.registration = true
        s.registrationURL = Self.amilia
        #expect(s.signUpLink(fallback: Self.cityPage, at: toronto("2026-12-12 09:40")) == Self.amilia)
        #expect(s.signUpLink(fallback: Self.cityPage, at: toronto("2026-12-12 11:29")) == Self.amilia)
        // Started or over: too late to sign up.
        #expect(s.signUpLink(fallback: Self.cityPage, at: toronto("2026-12-12 11:30")) == nil)
        #expect(s.signUpLink(fallback: Self.cityPage, at: toronto("2026-12-12 13:00")) == nil)
    }

    @Test func fallsBackToTheCityPage() {
        var s = session("s", "2026-12-12 11:30", "2026-12-12 12:50", facility: "beaconsfield-arena", activity: .shinny)
        s.registration = true
        let before = toronto("2026-12-12 09:40")
        #expect(s.signUpLink(fallback: Self.cityPage, at: before) == Self.cityPage)
        #expect(s.signUpLink(fallback: nil, at: before) == nil)
        // No sign-up needed: no button, even with a link.
        s.registration = false
        s.registrationURL = Self.amilia
        #expect(s.signUpLink(fallback: Self.cityPage, at: before) == nil)
    }
}
