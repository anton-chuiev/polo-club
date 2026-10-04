import EventKit
import Foundation
import PoloDomain

/// "Add to Calendar" behind a seam. Events are added through the system's `EKEventEditViewController`, which on
/// iOS 17+ runs out of process and needs no calendar permission — so the app never asks for access, and remembers
/// itself which club events the member saved.
protocol CalendarService {
    /// The store the system sheet saves through. No access is ever requested on it.
    var eventStore: EKEventStore { get }
    func contains(eventId: UUID) -> Bool
    func markAdded(eventId: UUID)
    /// Sign-out: the next member on this device starts with no events marked as added.
    func removeAll()
}

/// Only club event ids are stored — no personal data — so `UserDefaults` is enough.
struct EventKitCalendarService: CalendarService {
    private static let key = "calendar.addedEventIds"
    let eventStore = EKEventStore()
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func contains(eventId: UUID) -> Bool {
        addedEventIds.contains(eventId.uuidString)
    }

    func markAdded(eventId: UUID) {
        defaults.set(Array(addedEventIds.union([eventId.uuidString])), forKey: Self.key)
    }

    func removeAll() {
        defaults.removeObject(forKey: Self.key)
    }

    private var addedEventIds: Set<String> {
        Set(defaults.stringArray(forKey: Self.key) ?? [])
    }
}

extension EKEvent {
    /// The entry the system sheet opens with. It carries the club time zone, so Calendar shows the right local time
    /// on a phone set to another zone.
    static func draft(for event: ClubEvent, in store: EKEventStore) -> EKEvent {
        let draft = EKEvent(eventStore: store)
        draft.title = event.title
        draft.location = event.venue
        draft.startDate = event.start
        draft.endDate = event.end
        draft.timeZone = ClubEvent.clubTimeZone
        switch event.kind {
        case .match(let home, let away):
            draft.notes = "\(home.name) vs \(away.name) · Polo Club"
        case .social:
            draft.notes = "Polo Club"
        }
        return draft
    }
}
