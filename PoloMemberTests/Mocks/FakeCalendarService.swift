import EventKit
import Foundation
@testable import PoloMember

/// Records "added" events in memory. The store is never asked for access.
final class FakeCalendarService: CalendarService {
    let eventStore = EKEventStore()
    private(set) var added: Set<UUID>

    init(added: Set<UUID> = []) {
        self.added = added
    }

    func contains(eventId: UUID) -> Bool {
        added.contains(eventId)
    }

    func markAdded(eventId: UUID) {
        added.insert(eventId)
    }

    func removeAll() {
        added = []
    }
}
