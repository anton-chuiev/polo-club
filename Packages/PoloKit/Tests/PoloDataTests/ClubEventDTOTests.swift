import Foundation
import PoloData
import PoloDomain
import Testing

struct ClubEventDTOTests {
    static func json(kind: String = "match", start: String = "2026-10-05T12:00:00Z", end: String = "2026-10-05T14:00:00Z", teams: Bool = true) -> String {
        let teamFields = teams
            ? ##","home":{"name":"Highveld Lions","jerseyColor":"#C9A45C"},"away":{"name":"Cape Stallions","jerseyColor":"#1F4E8C"}"##
            : ""
        return #"""
        {"id":"E7E1A000-0003-4C5D-8E9F-000000000004","title":"Chukker Cup Quarter-final","kind":"\#(kind)","venue":"Field 1","start":"\#(start)","end":"\#(end)"\#(teamFields)}
        """#
    }

    func decode(_ json: String) throws -> ClubEvent {
        try JSONCoding.decoder.decode(ClubEventDTO.self, from: Data(json.utf8)).toDomain()
    }

    @Test("A match maps with both teams and their jersey colours")
    func mapsMatch() throws {
        let event = try decode(Self.json())

        #expect(event.title == "Chukker Cup Quarter-final")
        #expect(event.kind == .match(
            home: ClubEvent.Team(name: "Highveld Lions", jerseyColor: "#C9A45C"),
            away: ClubEvent.Team(name: "Cape Stallions", jerseyColor: "#1F4E8C")
        ))
        #expect(event.end.timeIntervalSince(event.start) == 2 * 3600)
    }

    @Test("A social event maps without teams")
    func mapsSocial() throws {
        let event = try decode(Self.json(kind: "social", teams: false))

        #expect(event.kind == .social)
    }

    @Test("An event that ends before it starts is rejected")
    func rejectsInvertedDates() {
        #expect(throws: (any Error).self) {
            try decode(Self.json(start: "2026-10-05T14:00:00Z", end: "2026-10-05T14:00:00Z"))
        }
    }

    @Test("An unknown kind is rejected")
    func rejectsUnknownKind() {
        #expect(throws: (any Error).self) {
            try decode(Self.json(kind: "auction"))
        }
    }

    @Test("A match without teams is rejected")
    func rejectsMatchWithoutTeams() {
        #expect(throws: (any Error).self) {
            try decode(Self.json(teams: false))
        }
    }

    @Test("Encoding and decoding round-trips both kinds")
    func roundTrips() throws {
        let match = try decode(Self.json())
        let social = try decode(Self.json(kind: "social", teams: false))

        for event in [match, social] {
            let data = try JSONCoding.encoder.encode(ClubEventDTO(event))
            #expect(try JSONCoding.decoder.decode(ClubEventDTO.self, from: data).toDomain() == event)
        }
    }
}
