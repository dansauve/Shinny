import Foundation
import Testing
@testable import ShinnyKit

@Suite struct DecodingTests {
    @Test func decodesTheSample() throws {
        let feed = try Fixtures.sample()
        #expect(feed.version == 1)
        #expect(feed.facilities.count == 5)
        #expect(feed.sessions.count == 6)
        let ringette = try #require(feed.sessions.first { $0.id == "e81d07" })
        #expect(ringette.activity == .ringette && ringette.activities == [.ringette])
        let mini = try #require(feed.sessions.first { $0.id == "f2a6c3" })
        #expect(mini.activity == .shinny && mini.activities == [.shinny, .ringette])
        #expect(mini.activitiesLabel == "Shinny · Ringette")
        #expect(feed.family.favourites == ["dorval-covered-rink", "beaconsfield-arena", "kirkland-arena"])
        let pdf = try #require(feed.sources.first { $0.id == "dorval-covered-season-pdf" })
        #expect(pdf.validFrom == Day(year: 2026, month: 9, day: 1))
        #expect(pdf.kind == .pdfSchedule)
        #expect(feed.sessions.first { $0.id == "b9d410" }?.registration == true)
        #expect(feed.sessions.first { $0.id == "a77e02" }?.stale == true)
        #expect(feed.sessions.first { $0.id == "3f1c9a" }?.method.isFromPDF == true)
        let undated = try #require(feed.notices.first { $0.facilityId == "bob-birnie-arena" })
        #expect(undated.from == nil && undated.to == nil)
        // 9:00 in Toronto, the session's own offset.
        #expect(feed.sessions[0].start == toronto("2026-12-12 09:00"))
    }

    @Test func decodesTheLiveSnapshot() throws {
        let feed = try Fixtures.live()
        #expect(feed.facilities.count == 40)
        #expect(feed.status.count == 36)
        #expect(feed.sessions.count == 150)
        #expect(feed.notices.count == 3)
        #expect(!feed.sessions.contains { $0.activity == .other && $0.rawLabel == nil })
        #expect(feed.sessions.contains { $0.method == .rule })
        #expect(feed.sessions.contains { $0.registration })
        let oval = try #require(feed.status.first { $0.facilityId == "pointe-claire-village-oval" })
        #expect(oval.state == .unknown)
        #expect(oval.rawLabel == "Not yet published")
        let ddo = try #require(feed.notices.first { $0.facilityId == "ddo-civic-centre-arenas" })
        #expect(ddo.from == nil)
        // Facilities with no status entry at all.
        let withStatus = Set(feed.status.map(\.facilityId))
        for id in ["beaconsfield-arena", "kirkland-arena", "bob-birnie-arena", "ddo-civic-centre-arenas"] {
            #expect(feed.facilities.contains { $0.id == id })
            #expect(!withStatus.contains(id))
        }
    }

    @Test func unknownValuesMissingOptionalsAndExtraFieldsNeverCrash() throws {
        let json = """
        {"version":1,"generatedAt":"2026-12-12T14:40Z","timezone":"America/Toronto","newTopLevel":{"x":1},
         "sources":[{"id":"s","url":"https://x.ca","kind":"carrier-pigeon","ok":true,"fetchedAt":null,"lastSuccessAt":null,"error":null}],
         "facilities":[{"id":"f","name":"F","city":"new-city","kind":"dome","lat":null,"lng":null,"address":null,"links":{"cityPage":null,"rules":[]}}],
         "status":[{"facilityId":"f","state":"slushy","rawLabel":null,"cityUpdatedAt":null,"observedAt":"2026-12-12T14:40:00Z","sourceId":"s","stale":false,"extra":true}],
         "sessions":[
           {"id":"a","facilityId":"f","activity":"curling","title":"Curling","rawLabel":"x","ageMin":null,"ageMax":null,
            "start":"2026-12-12T09:00:00-05:00","end":"2026-12-12T10:00:00-05:00","sourceId":"s","method":"telepathy"},
           {"id":"broken","facilityId":"f","title":"No times"},
           {"id":"b","facilityId":"f","activity":"shinny","title":"Shinny","start":"2026-12-12T10:00:00.000-05:00","end":"2026-12-12T11:00:00-05:00"}
         ],
         "notices":[],"family":{"favourites":["f"]}}
        """
        let feed = try FeedDecoding.decode(Data(json.utf8))
        #expect(feed.sources[0].kind == .unknown)
        #expect(feed.facilities[0].kind == .unknown)
        #expect(feed.facilities[0].cityName == "New-City")
        // the fallback can't spell these two
        #expect(CityNames.name(for: "sainte-anne-de-bellevue") == "Sainte-Anne-de-Bellevue")
        #expect(CityNames.name(for: "baie-durfe") == "Baie-D'Urfé")
        #expect(feed.status[0].state == .unknown)
        #expect(feed.sessions.map(\.id) == ["a", "b"])
        #expect(feed.sessions[0].activity == .other)
        #expect(feed.sessions[0].method == .unknown)
        #expect(feed.sessions[1].method == .unknown)
        #expect(feed.generatedAt == toronto("2026-12-12 09:40"))
    }

    @Test func onlyWebLinksAreKept() throws {
        let json = """
        {"version":1,"generatedAt":"2026-12-12T14:40Z",
         "sources":[{"id":"s","url":"tel:5145550100","kind":"rule","ok":true}],
         "facilities":[{"id":"f","name":"F","city":"dorval","kind":"arena",
           "links":{"cityPage":"shortcuts://run-shortcut?name=x","rules":["https://x.ca/rules.pdf","javascript:alert(1)","/rules.pdf"]}}],
         "notices":[{"facilityId":"f","text":"Holiday","url":"HTTPS://x.ca/holiday.pdf"}]}
        """
        let feed = try FeedDecoding.decode(Data(json.utf8))
        #expect(feed.sources[0].url == nil)
        #expect(feed.facilities[0].links.cityPage == nil)
        #expect(feed.facilities[0].links.rules.map(\.absoluteString) == ["https://x.ca/rules.pdf"])
        #expect(feed.notices[0].url?.host() == "x.ca")
    }

    @Test func alsoActivitiesAreLenient() throws {
        let json = """
        {"version":1,"generatedAt":"2026-12-12T14:40:00Z","sessions":[
          {"id":"a","facilityId":"f","activity":"shinny","title":"Mini","start":"2026-12-12T10:00:00-05:00","end":"2026-12-12T11:00:00-05:00",
           "alsoActivities":["ringette","curling","other","shinny","ringette"]},
          {"id":"b","facilityId":"f","activity":"stick_puck","title":"Stick","start":"2026-12-12T10:00:00-05:00","end":"2026-12-12T11:00:00-05:00",
           "alsoActivities":"ringette"},
          {"id":"c","facilityId":"f","activity":"public_skate","title":"Skate","start":"2026-12-12T10:00:00-05:00","end":"2026-12-12T11:00:00-05:00"}
        ]}
        """
        let feed = try FeedDecoding.decode(Data(json.utf8))
        // unknown, "other", the session's own activity and repeats are left out; a non-list is none
        #expect(feed.sessions.map(\.alsoActivities) == [[.ringette], [], []])
        #expect(feed.sessions.map(\.activitiesLabel) == ["Shinny · Ringette", "Stick & puck", "Public skate"])
    }

    @Test func missingArraysAndFamilyAreEmpty() throws {
        let feed = try FeedDecoding.decode(Data(#"{"version":1,"generatedAt":"2026-12-12T14:40:00Z"}"#.utf8))
        #expect(feed.sessions.isEmpty && feed.facilities.isEmpty && feed.family.favourites.isEmpty)
    }
}
