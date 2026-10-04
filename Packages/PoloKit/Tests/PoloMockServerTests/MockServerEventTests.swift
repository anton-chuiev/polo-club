import Foundation
import PoloData
import PoloDomain
import Testing
@testable import PoloMockServer

struct MockServerEventTests {
    static func event(_ title: String, startOffset hours: Double, duration: Double = 2) -> ClubEvent {
        let start = Demo.now.addingTimeInterval(hours * 3600)
        return ClubEvent(
            id: UUID(), title: title, kind: .social, venue: "Clubhouse",
            start: start, end: start.addingTimeInterval(duration * 3600)
        )
    }

    static func server(events: [ClubEvent]) -> MockServer {
        var seed = MockSeed.demo
        seed.events = events
        return MockServer(seed: seed, now: { Demo.now })
    }

    func titles(_ response: MockResponse) throws -> [String] {
        try response.decoded([ClubEventDTO].self).map { try $0.toDomain().title }
    }

    @Test("Members get upcoming events soonest first")
    func upcomingSorted() async throws {
        let server = Self.server(events: [
            Self.event("Final", startOffset: 48),
            Self.event("Brunch", startOffset: 3),
        ])

        let response = try await server.send("GET", "/events", token: Demo.memberToken)

        #expect(response.status == 200)
        #expect(try titles(response) == ["Brunch", "Final"])
    }

    @Test("Ended events are left out; one still in progress is kept")
    func dropsEndedEvents() async throws {
        let server = Self.server(events: [
            Self.event("Yesterday", startOffset: -24),
            Self.event("In progress", startOffset: -1, duration: 2),
            Self.event("Tomorrow", startOffset: 24),
        ])

        let response = try await server.send("GET", "/events", token: Demo.memberToken)

        #expect(try titles(response) == ["In progress", "Tomorrow"])
    }

    @Test("The schedule needs a member session")
    func requiresMember() async throws {
        let server = Self.server(events: [])

        let anonymous = try await server.send("GET", "/events")
        let guardSession = try await server.send("GET", "/events", token: Demo.guardToken)

        #expect(anonymous.status == 401)
        #expect(guardSession.status == 403)
    }

    @Test("Fixture events are placed relative to the demo's start day, in club time")
    func fixtureOffsets() throws {
        let seed = try MockSeed.loadFixtures(today: Demo.now)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = ClubEvent.clubTimeZone

        // "Twilight Chukkas": day offset 0, 17:30 club time, 90 minutes.
        let event = try #require(seed.events.first { $0.title == "Twilight Chukkas" })
        let start = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: event.start)

        #expect(start == DateComponents(year: 2026, month: 10, day: 3, hour: 17, minute: 30))
        #expect(event.end.timeIntervalSince(event.start) == 90 * 60)
        #expect(seed.events.contains { $0.end <= Demo.now }, "the fixture keeps a past event to show the filter")
    }
}
