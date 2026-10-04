import EventKit
import Foundation
import PoloDomain
import Testing
@testable import PoloMember

@MainActor
struct CalendarDraftTests {
    static let start = ISO8601DateFormatter().date(from: "2026-10-12T13:00:00Z")!

    @Test("The calendar entry carries the event's title, venue, times and the club time zone")
    func draftFields() {
        let event = ClubEvent(
            id: UUID(), title: "Chukker Cup Final",
            kind: .match(
                home: ClubEvent.Team(name: "Highveld Lions", jerseyColor: "#C9A45C"),
                away: ClubEvent.Team(name: "Durban Sharks", jerseyColor: "#2E7D7A")
            ),
            venue: "Field 1", start: Self.start, end: Self.start.addingTimeInterval(7200)
        )

        let draft = EKEvent.draft(for: event, in: EKEventStore())

        #expect(draft.title == "Chukker Cup Final")
        #expect(draft.location == "Field 1")
        #expect(draft.startDate == event.start)
        #expect(draft.endDate == event.end)
        #expect(draft.timeZone == ClubEvent.clubTimeZone)
        #expect(draft.notes == "Highveld Lions vs Durban Sharks · Polo Club")
    }
}
