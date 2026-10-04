import EventKit
import Foundation
import Observation
import PoloData
import PoloDomain

/// The club schedule: shows the cached events straight away (offline included), refreshes them from the club,
/// and groups the upcoming ones by day in the club's time zone.
@Observable
final class ScheduleViewModel {
    enum Phase: Equatable {
        case loading
        /// Everything the club sent; past events are filtered out when read, so a stale cache doesn't show them.
        case ready([ClubEvent])
        case failed(ScheduleLoadError)
    }

    enum Mode: Hashable {
        case list
        case calendar
    }

    enum DayTitle: Equatable {
        case today
        case tomorrow
        case date(Date)
    }

    struct DaySection: Identifiable, Equatable {
        /// Start of the day in club time.
        let day: Date
        let events: [ClubEvent]

        var id: Date { day }
    }

    typealias Refresh = () async throws(APIError) -> [ClubEvent]

    private(set) var phase: Phase
    /// The last refresh couldn't reach the club; the cached schedule is shown.
    private(set) var isOffline = false
    private(set) var isRefreshing = false
    private(set) var addedEventIds: Set<UUID> = []
    var mode: Mode = .list
    /// Start of the day picked in the calendar, in club time; today until the member picks another.
    var selectedDay: Date
    /// The event the system "Add to Calendar" sheet is open for.
    var eventToAdd: ClubEvent?

    /// Gregorian, in the club's time zone: days and times read as on the club board wherever the phone is.
    let calendar: Calendar
    private let refreshEvents: Refresh
    private let calendarService: any CalendarService
    private let now: () -> Date
    private let onUnauthorized: () async -> Void

    init(
        cached: [ClubEvent]?,
        refresh: @escaping Refresh,
        calendarService: any CalendarService,
        now: @escaping () -> Date = Date.init,
        onUnauthorized: @escaping () async -> Void
    ) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = ClubEvent.clubTimeZone
        self.calendar = calendar
        phase = cached.map(Phase.ready) ?? .loading
        refreshEvents = refresh
        self.calendarService = calendarService
        self.now = now
        self.onUnauthorized = onUnauthorized
        selectedDay = calendar.startOfDay(for: now())
        if let cached {
            syncAddedEvents(cached)
        }
    }

    /// What the system "Add to Calendar" sheet saves through.
    var eventStore: EKEventStore {
        calendarService.eventStore
    }

    /// Events that haven't ended yet, soonest first.
    var upcomingEvents: [ClubEvent] {
        guard case .ready(let events) = phase else { return [] }
        let now = now()
        return events.filter { $0.end > now }.sorted { $0.start < $1.start }
    }

    var sections: [DaySection] {
        Dictionary(grouping: upcomingEvents) { calendar.startOfDay(for: $0.start) }
            .map { DaySection(day: $0.key, events: $0.value.sorted { $0.start < $1.start }) }
            .sorted { $0.day < $1.day }
    }

    /// Days with at least one upcoming event — the calendar puts a dot under them.
    var eventDays: Set<Date> {
        Set(upcomingEvents.map { calendar.startOfDay(for: $0.start) })
    }

    var today: Date {
        calendar.startOfDay(for: now())
    }

    func events(on day: Date) -> [ClubEvent] {
        let start = calendar.startOfDay(for: day)
        return sections.first { $0.day == start }?.events ?? []
    }

    func title(for day: Date) -> DayTitle {
        let today = today
        if day == today { return .today }
        if day == calendar.date(byAdding: .day, value: 1, to: today) { return .tomorrow }
        return .date(day)
    }

    func select(_ day: Date) {
        selectedDay = calendar.startOfDay(for: day)
    }

    /// Offline or a server error keeps the cached schedule on screen.
    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        if case .failed = phase {
            phase = .loading
        }
        do {
            let events = try await refreshEvents()
            phase = .ready(events)
            syncAddedEvents(events)
            isOffline = false
        } catch .cancelled {
            return
        } catch .unauthorized {
            await onUnauthorized()
        } catch {
            let failure = ScheduleLoadError(error)
            if case .ready = phase {
                isOffline = failure == .offline
            } else {
                phase = .failed(failure)
            }
        }
    }

    // MARK: - Add to Calendar

    func isAdded(_ event: ClubEvent) -> Bool {
        addedEventIds.contains(event.id)
    }

    func addToCalendar(_ event: ClubEvent) {
        eventToAdd = event
    }

    /// The system sheet closed; only a save marks the event as added — the member may have cancelled.
    func didFinishAdding(_ event: ClubEvent, saved: Bool) {
        if saved {
            calendarService.markAdded(eventId: event.id)
            addedEventIds.insert(event.id)
        }
        eventToAdd = nil
    }

    private func syncAddedEvents(_ events: [ClubEvent]) {
        addedEventIds = Set(events.map(\.id).filter { calendarService.contains(eventId: $0) })
    }
}

enum ScheduleLoadError: Error, Equatable, LocalizedError {
    case offline
    case unavailable

    init(_ error: APIError) {
        self = error == .offline ? .offline : .unavailable
    }

    var errorDescription: String? {
        switch self {
        case .offline: "No connection. The schedule loads once you're online, then it's available offline too."
        case .unavailable: "The schedule couldn't be loaded. Try again in a moment."
        }
    }
}
