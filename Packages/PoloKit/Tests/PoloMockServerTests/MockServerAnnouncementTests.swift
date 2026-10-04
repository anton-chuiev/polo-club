import Foundation
import PoloData
import PoloDomain
import Testing
@testable import PoloMockServer

struct MockServerAnnouncementTests {
    static func announcement(_ title: String, hoursAgo: Double, pinned: Bool = false) -> Announcement {
        Announcement(
            id: UUID(), title: title, body: "Body", category: .members,
            publishedAt: Demo.now.addingTimeInterval(-hoursAgo * 3600), isPinned: pinned
        )
    }

    static func server(announcements: [Announcement]) -> MockServer {
        var seed = MockSeed.demo
        seed.announcements = announcements
        return MockServer(seed: seed, now: { Demo.now })
    }

    @Test("Members get the feed newest first, pinned or not")
    func newestFirst() async throws {
        let server = Self.server(announcements: [
            Self.announcement("Last week", hoursAgo: 168),
            Self.announcement("Pinned yesterday", hoursAgo: 24, pinned: true),
            Self.announcement("This morning", hoursAgo: 2),
        ])

        let response = try await server.send("GET", "/announcements", token: Demo.memberToken)

        #expect(response.status == 200)
        let titles = try response.decoded([AnnouncementDTO].self).map { try $0.toDomain().title }
        #expect(titles == ["This morning", "Pinned yesterday", "Last week"])
    }

    @Test("The feed needs a member session")
    func requiresMember() async throws {
        let server = Self.server(announcements: [])

        let anonymous = try await server.send("GET", "/announcements")
        let guardSession = try await server.send("GET", "/announcements", token: Demo.guardToken)

        #expect(anonymous.status == 401)
        #expect(guardSession.status == 403)
    }

    @Test("Fixture announcements are dated back from the demo's start")
    func fixtureOffsets() throws {
        let seed = try MockSeed.loadFixtures(today: Demo.now)

        // The pinned urgent notice: 35 minutes ago.
        let urgent = try #require(seed.announcements.first { $0.category == .urgent })
        #expect(urgent.isPinned)
        #expect(Demo.now.timeIntervalSince(urgent.publishedAt) == 35 * 60)
        #expect(seed.announcements.allSatisfy { $0.publishedAt <= Demo.now })
    }

    @Test("Related events in the fixture point at events that exist")
    func fixtureRelatedEvents() throws {
        let seed = try MockSeed.loadFixtures(today: Demo.now)
        let eventIds = Set(seed.events.map(\.id))
        let related = seed.announcements.compactMap(\.relatedEventId)

        #expect(!related.isEmpty)
        #expect(related.allSatisfy(eventIds.contains))
    }
}
