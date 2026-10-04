import Foundation
import PoloData
import PoloDomain
import Testing
@testable import PoloMember

/// A class so `deinit` can remove each test's defaults suite (read flags).
@MainActor
final class UpdatesViewModelTests {
    static let now = ISO8601DateFormatter().date(from: "2026-10-04T08:00:00Z")!

    static func announcement(
        _ title: String, hoursAgo: Double, pinned: Bool = false, relatedEventId: UUID? = nil
    ) -> Announcement {
        Announcement(
            id: UUID(), title: title, body: "Body", category: pinned ? .urgent : .members,
            publishedAt: now.addingTimeInterval(-hoursAgo * 3600), isPinned: pinned, relatedEventId: relatedEventId
        )
    }

    static func event(startingIn hours: Double) -> ClubEvent {
        let start = now.addingTimeInterval(hours * 3600)
        return ClubEvent(id: UUID(), title: "Semi-final", kind: .social, venue: "Field 1", start: start, end: start.addingTimeInterval(7200))
    }

    let suiteName = "UpdatesViewModelTests-\(UUID().uuidString)"
    let defaults: UserDefaults
    let readStore: AnnouncementReadStore
    let calendarService = FakeCalendarService()

    init() throws {
        defaults = try #require(UserDefaults(suiteName: suiteName))
        readStore = AnnouncementReadStore(defaults: defaults)
    }

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
    }

    func makeViewModel(
        cached: [Announcement]? = nil,
        refresh: @escaping UpdatesViewModel.Refresh = { () throws(APIError) in [] },
        events: [ClubEvent]? = nil,
        onUnauthorized: @escaping () async -> Void = {}
    ) -> UpdatesViewModel {
        UpdatesViewModel(
            cached: cached, refresh: refresh, cachedEvents: { events }, readStore: readStore,
            calendarService: calendarService, now: { Self.now }, onUnauthorized: onUnauthorized
        )
    }

    // MARK: - Feed

    @Test("The pinned notice comes first, then the newest")
    func ordering() {
        let viewModel = makeViewModel(cached: [
            Self.announcement("Last week", hoursAgo: 168),
            Self.announcement("This morning", hoursAgo: 2),
            Self.announcement("Pinned yesterday", hoursAgo: 24, pinned: true),
        ])

        #expect(viewModel.announcements.map(\.title) == ["Pinned yesterday", "This morning", "Last week"])
    }

    @Test("Without a cache the feed loads, then shows")
    func loadsWithoutCache() async {
        let fresh = [Self.announcement("Brunch", hoursAgo: 1)]
        let gate = AsyncGate()
        let viewModel = makeViewModel(refresh: { () throws(APIError) in
            await gate.wait()
            return fresh
        })
        #expect(viewModel.phase == .loading)

        let refresh = Task { await viewModel.refresh() }
        await gate.open()
        await refresh.value

        #expect(viewModel.phase == .ready(fresh))
    }

    @Test("Offline, the cached feed stays and the offline notice shows")
    func offlineKeepsCache() async {
        let cached = [Self.announcement("Brunch", hoursAgo: 1)]
        let viewModel = makeViewModel(cached: cached, refresh: { () throws(APIError) in throw .offline })

        await viewModel.refresh()

        #expect(viewModel.phase == .ready(cached))
        #expect(viewModel.isOffline)
    }

    @Test("Without a cache, a failure is shown and a retry recovers")
    func failureThenRetry() async {
        nonisolated(unsafe) var isOnline = false
        let fresh = [Self.announcement("Brunch", hoursAgo: 1)]
        let viewModel = makeViewModel(refresh: { () throws(APIError) in
            guard isOnline else { throw .server(status: 500, code: nil) }
            return fresh
        })

        await viewModel.refresh()
        #expect(viewModel.phase == .failed(.unavailable))

        isOnline = true
        await viewModel.refresh()
        #expect(viewModel.phase == .ready(fresh))
        #expect(!viewModel.isOffline)
    }

    @Test("An expired session signs the member out")
    func unauthorizedSignsOut() async {
        var signedOut = false
        let viewModel = makeViewModel(refresh: { () throws(APIError) in throw .unauthorized }, onUnauthorized: { signedOut = true })

        await viewModel.refresh()

        #expect(signedOut)
    }

    @Test("A cancelled refresh changes nothing")
    func cancellationIgnored() async {
        let cached = [Self.announcement("Brunch", hoursAgo: 1)]
        let viewModel = makeViewModel(cached: cached, refresh: { () throws(APIError) in throw .cancelled })

        await viewModel.refresh()

        #expect(viewModel.phase == .ready(cached))
        #expect(!viewModel.isOffline)
    }

    // MARK: - Read state

    @Test("Everything starts unread; opening one marks it read and lowers the count")
    func markRead() {
        let first = Self.announcement("Brunch", hoursAgo: 1)
        let second = Self.announcement("Results", hoursAgo: 3)
        let viewModel = makeViewModel(cached: [first, second])
        #expect(viewModel.unreadCount == 2)

        viewModel.markRead(first)

        #expect(!viewModel.isUnread(first))
        #expect(viewModel.isUnread(second))
        #expect(viewModel.unreadCount == 1)
    }

    @Test("Read flags survive a relaunch")
    func readFlagsPersist() {
        let announcement = Self.announcement("Brunch", hoursAgo: 1)
        makeViewModel(cached: [announcement]).markRead(announcement)

        let relaunched = makeViewModel(cached: [announcement])

        #expect(relaunched.unreadCount == 0)
    }

    @Test("A read id no longer in the feed doesn't count")
    func unreadCountsOnlyFeed() {
        readStore.markRead(UUID())

        let viewModel = makeViewModel(cached: [Self.announcement("Brunch", hoursAgo: 1)])

        #expect(viewModel.unreadCount == 1)
    }

    // MARK: - Deep links

    @Test("A linked announcement already cached is found without a refresh")
    func linkedAnnouncementCached() async {
        let announcement = Self.announcement("Brunch", hoursAgo: 1)
        var refreshCount = 0
        let viewModel = makeViewModel(cached: [announcement], refresh: { () throws(APIError) in
            refreshCount += 1
            return [announcement]
        })

        await viewModel.loadIfMissing(announcement.id)

        #expect(refreshCount == 0)
        #expect(viewModel.announcement(id: announcement.id) == announcement)
    }

    @Test("A linked announcement not cached yet is fetched")
    func linkedAnnouncementFetched() async {
        let fresh = Self.announcement("Urgent", hoursAgo: 0.1, pinned: true)
        let viewModel = makeViewModel(cached: [], refresh: { () throws(APIError) in [fresh] })

        await viewModel.loadIfMissing(fresh.id)

        #expect(viewModel.announcement(id: fresh.id) == fresh)
    }

    // MARK: - Related event

    @Test("The related event comes from the schedule cache")
    func relatedEvent() {
        let event = Self.event(startingIn: 48)
        let announcement = Self.announcement("Line-ups", hoursAgo: 1, relatedEventId: event.id)
        let viewModel = makeViewModel(cached: [announcement], events: [Self.event(startingIn: 2), event])

        #expect(viewModel.relatedEvent(for: announcement) == event)
    }

    @Test("No related event when it has ended, isn't cached, or none is named")
    func noRelatedEvent() {
        let ended = Self.event(startingIn: -5)
        let viewModel = makeViewModel(events: [ended])

        #expect(viewModel.relatedEvent(for: Self.announcement("Results", hoursAgo: 1, relatedEventId: ended.id)) == nil)
        #expect(viewModel.relatedEvent(for: Self.announcement("Unknown", hoursAgo: 1, relatedEventId: UUID())) == nil)
        #expect(viewModel.relatedEvent(for: Self.announcement("Plain", hoursAgo: 1)) == nil)
        #expect(makeViewModel(events: nil).relatedEvent(for: Self.announcement("No cache", hoursAgo: 1, relatedEventId: ended.id)) == nil)
    }

    @Test("Add to Calendar marks the related event only after a save")
    func addRelatedEvent() {
        let event = Self.event(startingIn: 48)
        let viewModel = makeViewModel(events: [event])

        viewModel.addToCalendar(event)
        #expect(viewModel.eventToAdd == event)
        viewModel.didFinishAdding(event, saved: false)
        #expect(!viewModel.isAdded(event))

        viewModel.addToCalendar(event)
        viewModel.didFinishAdding(event, saved: true)
        #expect(viewModel.isAdded(event))
        #expect(calendarService.added == [event.id])
        #expect(viewModel.eventToAdd == nil)
    }
}
