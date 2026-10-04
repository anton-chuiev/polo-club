import Foundation
import PoloData
import PoloDomain
import Testing

struct AnnouncementDTOTests {
    static func json(category: String = "match", relatedEvent: Bool = true) -> String {
        let related = relatedEvent ? #","relatedEventId":"E7E1A000-0003-4C5D-8E9F-000000000006""# : ""
        return #"""
        {"id":"A77E0000-0011-4C5D-8E9F-000000000002","title":"Semi-final line-ups","body":"Gates open an hour early.","category":"\#(category)","publishedAt":"2026-10-04T09:00:00Z","pinned":false\#(related)}
        """#
    }

    func decode(_ json: String) throws -> Announcement {
        try JSONCoding.decoder.decode(AnnouncementDTO.self, from: Data(json.utf8)).toDomain()
    }

    @Test("An announcement maps with its category and related event", arguments: Announcement.Category.allCases)
    func mapsCategory(_ category: Announcement.Category) throws {
        let announcement = try decode(Self.json(category: category.rawValue))

        #expect(announcement.category == category)
        #expect(announcement.relatedEventId == UUID(uuidString: "E7E1A000-0003-4C5D-8E9F-000000000006"))
        #expect(!announcement.isPinned)
    }

    @Test("The related event is optional")
    func withoutRelatedEvent() throws {
        let announcement = try decode(Self.json(relatedEvent: false))

        #expect(announcement.relatedEventId == nil)
    }

    @Test("An unknown category is rejected")
    func rejectsUnknownCategory() {
        #expect(throws: (any Error).self) {
            try decode(Self.json(category: "gossip"))
        }
    }

    @Test("Encoding and decoding round-trips")
    func roundTrips() throws {
        let announcement = try decode(Self.json())

        let data = try JSONCoding.encoder.encode(AnnouncementDTO(announcement))

        #expect(try JSONCoding.decoder.decode(AnnouncementDTO.self, from: data).toDomain() == announcement)
    }
}
