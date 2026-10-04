import EventKit
import Foundation
import Observation
import PoloData
import PoloDomain

/// The club's announcements: shows the cached feed straight away (offline included), refreshes it from the club,
/// and tracks which ones the member has opened.
@Observable
final class UpdatesViewModel {
    enum Phase: Equatable {
        case loading
        case ready([Announcement])
        case failed(UpdatesLoadError)
    }

    typealias Refresh = () async throws(APIError) -> [Announcement]

    private(set) var phase: Phase
    /// The last refresh couldn't reach the club; the cached feed is shown.
    private(set) var isOffline = false
    private(set) var isRefreshing = false
    private(set) var readIds: Set<UUID>
    private(set) var addedEventIds: Set<UUID> = []
    /// The related event the system "Add to Calendar" sheet is open for.
    var eventToAdd: ClubEvent?

    private let refreshAnnouncements: Refresh
    private let cachedEvents: () -> [ClubEvent]?
    private let readStore: AnnouncementReadStore
    private let calendarService: any CalendarService
    private let now: () -> Date
    private let onUnauthorized: () async -> Void

    /// - Parameter cachedEvents: the Schedule tab's cache, where a related event is looked up.
    init(
        cached: [Announcement]?,
        refresh: @escaping Refresh,
        cachedEvents: @escaping () -> [ClubEvent]?,
        readStore: AnnouncementReadStore,
        calendarService: any CalendarService,
        now: @escaping () -> Date = Date.init,
        onUnauthorized: @escaping () async -> Void
    ) {
        phase = cached.map(Phase.ready) ?? .loading
        refreshAnnouncements = refresh
        self.cachedEvents = cachedEvents
        self.readStore = readStore
        self.calendarService = calendarService
        self.now = now
        self.onUnauthorized = onUnauthorized
        readIds = readStore.readIds()
    }

    /// Pinned first, then newest first.
    var announcements: [Announcement] {
        guard case .ready(let announcements) = phase else { return [] }
        return announcements.sorted {
            $0.isPinned != $1.isPinned ? $0.isPinned : $0.publishedAt > $1.publishedAt
        }
    }

    var unreadCount: Int {
        announcements.filter(isUnread).count
    }

    /// What "2 h ago" is measured against.
    var currentDate: Date {
        now()
    }

    var eventStore: EKEventStore {
        calendarService.eventStore
    }

    func isUnread(_ announcement: Announcement) -> Bool {
        !readIds.contains(announcement.id)
    }

    func announcement(id: UUID) -> Announcement? {
        announcements.first { $0.id == id }
    }

    func markRead(_ announcement: Announcement) {
        guard isUnread(announcement) else { return }
        readStore.markRead(announcement.id)
        readIds.insert(announcement.id)
    }

    /// The event an announcement is about, if the schedule has it — past events and an empty cache give `nil`.
    func relatedEvent(for announcement: Announcement) -> ClubEvent? {
        guard let id = announcement.relatedEventId else { return nil }
        let now = now()
        return cachedEvents()?.first { $0.id == id && $0.end > now }
    }

    /// A deep link may name an announcement this device hasn't fetched yet.
    func loadIfMissing(_ id: UUID) async {
        guard announcement(id: id) == nil else { return }
        await refresh()
    }

    /// Offline or a server error keeps the cached feed on screen.
    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }
        if case .failed = phase {
            phase = .loading
        }
        do {
            phase = .ready(try await refreshAnnouncements())
            isOffline = false
        } catch .cancelled {
            return
        } catch .unauthorized {
            await onUnauthorized()
        } catch {
            let failure = UpdatesLoadError(error)
            if case .ready = phase {
                isOffline = failure == .offline
            } else {
                phase = .failed(failure)
            }
        }
    }

    // MARK: - Add to Calendar

    func isAdded(_ event: ClubEvent) -> Bool {
        addedEventIds.contains(event.id) || calendarService.contains(eventId: event.id)
    }

    func addToCalendar(_ event: ClubEvent) {
        eventToAdd = event
    }

    /// Only a save marks the event as added — the member may have cancelled the system sheet.
    func didFinishAdding(_ event: ClubEvent, saved: Bool) {
        if saved {
            calendarService.markAdded(eventId: event.id)
            addedEventIds.insert(event.id)
        }
        eventToAdd = nil
    }
}

enum UpdatesLoadError: Error, Equatable, LocalizedError {
    case offline
    case unavailable

    init(_ error: APIError) {
        self = error == .offline ? .offline : .unavailable
    }

    var errorDescription: String? {
        switch self {
        case .offline: "No connection. Club updates load once you're online, then they're available offline too."
        case .unavailable: "Club updates couldn't be loaded. Try again in a moment."
        }
    }
}
