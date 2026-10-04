import Foundation
import PoloData
import PoloDomain
import Testing
@testable import PoloMember

@MainActor
struct ScheduleViewModelTests {
    /// Sat 4 Oct 2026, 10:00 in the club (08:00 UTC).
    static let now = ISO8601DateFormatter().date(from: "2026-10-04T08:00:00Z")!

    static func date(_ iso: String) -> Date {
        ISO8601DateFormatter().date(from: iso)!
    }

    static func event(_ title: String, start: String, hours: Double = 2, kind: ClubEvent.Kind = .social) -> ClubEvent {
        let start = date(start)
        return ClubEvent(id: UUID(), title: title, kind: kind, venue: "Clubhouse", start: start, end: start.addingTimeInterval(hours * 3600))
    }

    let calendarService = FakeCalendarService()

    func makeViewModel(
        cached: [ClubEvent]? = nil,
        refresh: @escaping ScheduleViewModel.Refresh = { () throws(APIError) in [] },
        onUnauthorized: @escaping () async -> Void = {}
    ) -> ScheduleViewModel {
        ScheduleViewModel(
            cached: cached, refresh: refresh, calendarService: calendarService,
            now: { Self.now }, onUnauthorized: onUnauthorized
        )
    }

    /// Start of the given club day.
    func clubDay(_ viewModel: ScheduleViewModel, _ iso: String) -> Date {
        viewModel.calendar.startOfDay(for: Self.date(iso))
    }

    // MARK: - Loading

    @Test("A cached schedule shows immediately, before any refresh")
    func showsCache() {
        let cached = [Self.event("Brunch", start: "2026-10-05T09:00:00Z")]

        let viewModel = makeViewModel(cached: cached)

        #expect(viewModel.phase == .ready(cached))
    }

    @Test("Without a cache the schedule loads, then shows")
    func loadsWithoutCache() async {
        let fresh = [Self.event("Brunch", start: "2026-10-05T09:00:00Z")]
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

    @Test("Offline, the cached schedule stays and the offline notice shows")
    func offlineKeepsCache() async {
        let cached = [Self.event("Brunch", start: "2026-10-05T09:00:00Z")]
        let viewModel = makeViewModel(cached: cached, refresh: { () throws(APIError) in throw .offline })

        await viewModel.refresh()

        #expect(viewModel.phase == .ready(cached))
        #expect(viewModel.isOffline)
    }

    @Test("A server error keeps the cache without the offline notice")
    func serverErrorKeepsCache() async {
        let cached = [Self.event("Brunch", start: "2026-10-05T09:00:00Z")]
        let viewModel = makeViewModel(cached: cached, refresh: { () throws(APIError) in throw .server(status: 500, code: nil) })

        await viewModel.refresh()

        #expect(viewModel.phase == .ready(cached))
        #expect(!viewModel.isOffline)
    }

    @Test("Without a cache, offline shows a retryable failure")
    func offlineWithoutCache() async {
        let viewModel = makeViewModel(refresh: { () throws(APIError) in throw .offline })

        await viewModel.refresh()

        #expect(viewModel.phase == .failed(.offline))
    }

    @Test("A successful retry after a failure shows the schedule and clears the offline notice")
    func retryRecovers() async {
        let fresh = [Self.event("Brunch", start: "2026-10-05T09:00:00Z")]
        var isOnline = false
        let viewModel = makeViewModel(refresh: { () throws(APIError) in
            guard isOnline else { throw .offline }
            return fresh
        })
        await viewModel.refresh()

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
        let viewModel = makeViewModel(refresh: { () throws(APIError) in throw .cancelled })

        await viewModel.refresh()

        #expect(viewModel.phase == .loading)
    }

    // MARK: - Grouping

    @Test("Upcoming events are grouped by club day, soonest first; ended ones are left out")
    func groupsByDay() {
        let viewModel = makeViewModel(cached: [
            Self.event("Final", start: "2026-10-12T13:00:00Z"),
            Self.event("Dinner", start: "2026-10-04T17:00:00Z"),
            Self.event("Ended", start: "2026-10-04T05:00:00Z", hours: 1),
            Self.event("Chukkas", start: "2026-10-04T15:30:00Z"),
        ])

        let sections = viewModel.sections

        #expect(sections.map(\.day) == [clubDay(viewModel, "2026-10-04T12:00:00Z"), clubDay(viewModel, "2026-10-12T12:00:00Z")])
        #expect(sections.map { $0.events.map(\.title) } == [["Chukkas", "Dinner"], ["Final"]])
    }

    @Test("An event in progress is still upcoming")
    func inProgressIsUpcoming() {
        let viewModel = makeViewModel(cached: [Self.event("Clinic", start: "2026-10-04T07:00:00Z", hours: 2)])

        #expect(viewModel.upcomingEvents.map(\.title) == ["Clinic"])
    }

    @Test("A late-evening event stays on its club day, though it's the next day in UTC")
    func groupsInClubTimeZone() {
        // 23:30 SAST on Sun 5 Oct is 21:30 UTC on 5 Oct; 00:30 SAST on Mon 6 Oct is 22:30 UTC on 5 Oct.
        let viewModel = makeViewModel(cached: [
            Self.event("Late show", start: "2026-10-05T21:30:00Z", hours: 1),
            Self.event("After midnight", start: "2026-10-05T22:30:00Z", hours: 1),
        ])

        #expect(viewModel.sections.map { $0.events.map(\.title) } == [["Late show"], ["After midnight"]])
    }

    @Test("Section titles read Today and Tomorrow, then the date")
    func dayTitles() {
        let viewModel = makeViewModel()
        let today = clubDay(viewModel, "2026-10-04T12:00:00Z")
        let tomorrow = clubDay(viewModel, "2026-10-05T12:00:00Z")
        let later = clubDay(viewModel, "2026-10-06T12:00:00Z")

        #expect(viewModel.title(for: today) == .today)
        #expect(viewModel.title(for: tomorrow) == .tomorrow)
        #expect(viewModel.title(for: later) == .date(later))
    }

    @Test("A schedule with only ended events has no sections")
    func emptySchedule() {
        let viewModel = makeViewModel(cached: [Self.event("Ended", start: "2026-10-03T08:00:00Z")])

        #expect(viewModel.sections.isEmpty)
    }

    // MARK: - Calendar

    @Test("The calendar marks the days that have upcoming events")
    func eventDays() {
        let viewModel = makeViewModel(cached: [
            Self.event("Chukkas", start: "2026-10-04T15:30:00Z"),
            Self.event("Dinner", start: "2026-10-04T17:00:00Z"),
            Self.event("Final", start: "2026-10-12T13:00:00Z"),
            Self.event("Ended", start: "2026-10-02T08:00:00Z"),
        ])

        #expect(viewModel.eventDays == [clubDay(viewModel, "2026-10-04T12:00:00Z"), clubDay(viewModel, "2026-10-12T12:00:00Z")])
    }

    @Test("Today is selected first; picking a day lists its events")
    func selectedDayEvents() {
        let viewModel = makeViewModel(cached: [
            Self.event("Chukkas", start: "2026-10-04T15:30:00Z"),
            Self.event("Final", start: "2026-10-12T13:00:00Z"),
        ])
        #expect(viewModel.events(on: viewModel.selectedDay).map(\.title) == ["Chukkas"])

        viewModel.select(Self.date("2026-10-12T20:00:00Z"))

        #expect(viewModel.selectedDay == clubDay(viewModel, "2026-10-12T12:00:00Z"))
        #expect(viewModel.events(on: viewModel.selectedDay).map(\.title) == ["Final"])
    }

    @Test("A day without events lists nothing")
    func dayWithoutEvents() {
        let viewModel = makeViewModel(cached: [Self.event("Final", start: "2026-10-12T13:00:00Z")])

        #expect(viewModel.events(on: Self.date("2026-10-07T12:00:00Z")).isEmpty)
    }

    // MARK: - Add to Calendar

    @Test("Saving in the system sheet marks the event as added")
    func savedMarksAdded() {
        let event = Self.event("Final", start: "2026-10-12T13:00:00Z")
        let viewModel = makeViewModel(cached: [event])

        viewModel.addToCalendar(event)
        #expect(viewModel.eventToAdd == event)
        viewModel.didFinishAdding(event, saved: true)

        #expect(viewModel.isAdded(event))
        #expect(calendarService.contains(eventId: event.id))
        #expect(viewModel.eventToAdd == nil)
    }

    @Test("Cancelling the system sheet doesn't mark the event")
    func cancelledDoesNotMark() {
        let event = Self.event("Final", start: "2026-10-12T13:00:00Z")
        let viewModel = makeViewModel(cached: [event])

        viewModel.addToCalendar(event)
        viewModel.didFinishAdding(event, saved: false)

        #expect(!viewModel.isAdded(event))
        #expect(!calendarService.contains(eventId: event.id))
        #expect(viewModel.eventToAdd == nil)
    }

    @Test("Events added earlier show as added after a refresh")
    func addedSurvivesRefresh() async {
        let event = Self.event("Final", start: "2026-10-12T13:00:00Z")
        calendarService.markAdded(eventId: event.id)
        let viewModel = makeViewModel(refresh: { () throws(APIError) in [event] })

        await viewModel.refresh()

        #expect(viewModel.isAdded(event))
    }
}
