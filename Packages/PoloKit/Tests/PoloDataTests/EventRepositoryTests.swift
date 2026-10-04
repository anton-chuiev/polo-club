import Foundation
import PoloData
import PoloDomain
import PoloMockServer
import Testing

/// A class so `deinit` can remove each test's temporary directory — Swift Testing makes a fresh instance per test.
final class EventRepositoryTests {
    static let brunchJSON = #"""
    [{"id":"E7E1A000-0003-4C5D-8E9F-000000000005","title":"Members' Sunday Brunch","kind":"social","venue":"Clubhouse","start":"2026-10-05T09:00:00Z","end":"2026-10-05T11:30:00Z"}]
    """#
    static let finalJSON = ##"""
    [{"id":"E7E1A000-0003-4C5D-8E9F-000000000008","title":"Chukker Cup Final","kind":"match","venue":"Field 1","start":"2026-10-12T13:00:00Z","end":"2026-10-12T15:00:00Z","home":{"name":"Highveld Lions","jerseyColor":"#C9A45C"},"away":{"name":"Durban Sharks","jerseyColor":"#2E7D7A"}}]
    """##

    let directory = FileManager.default.temporaryDirectory.appending(path: "EventRepositoryTests-\(UUID().uuidString)")
    let fence = SessionFence()
    let cache: FileValueStore<[ClubEvent]>

    init() {
        cache = FileValueStore(url: directory.appending(path: "events.json"))
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    func makeRepository(_ respond: @escaping @Sendable (MockRequest) async throws -> MockResponse) -> EventRepository {
        EventRepository(api: StubbedClient(respond: respond).client, cache: cache, fence: fence)
    }

    @Test("A refresh returns the schedule and caches it for offline")
    func refreshCaches() async throws {
        let repository = makeRepository { _ in MockResponse(status: 200, json: Self.brunchJSON) }

        let events = try await repository.refresh()

        #expect(events.map(\.title) == ["Members' Sunday Brunch"])
        #expect(repository.cachedEvents() == events)
    }

    @Test("A new server list replaces the cached one")
    func serverListReplacesCache() async throws {
        _ = try await makeRepository { _ in MockResponse(status: 200, json: Self.brunchJSON) }.refresh()

        let repository = makeRepository { _ in MockResponse(status: 200, json: Self.finalJSON) }
        _ = try await repository.refresh()

        #expect(repository.cachedEvents()?.map(\.title) == ["Chukker Cup Final"])
    }

    @Test("Offline, the refresh fails and the cache stays")
    func offlineKeepsCache() async throws {
        let cached = try await makeRepository { _ in MockResponse(status: 200, json: Self.brunchJSON) }.refresh()
        let repository = makeRepository { _ in throw URLError(.notConnectedToInternet) }

        await #expect(throws: APIError.offline) {
            try await repository.refresh()
        }
        #expect(repository.cachedEvents() == cached)
    }

    @Test("An unreadable server response leaves the cache untouched")
    func decodingErrorKeepsCache() async throws {
        let cached = try await makeRepository { _ in MockResponse(status: 200, json: Self.brunchJSON) }.refresh()
        let repository = makeRepository { _ in MockResponse(status: 200, json: #"[{"id":"x"}]"#) }

        await #expect(throws: APIError.decoding) {
            try await repository.refresh()
        }
        #expect(repository.cachedEvents() == cached)
    }

    @Test("Clearing forgets the cached schedule")
    func clearDeletesCache() async throws {
        let repository = makeRepository { _ in MockResponse(status: 200, json: Self.brunchJSON) }
        _ = try await repository.refresh()

        repository.clear()

        #expect(repository.cachedEvents() == nil)
    }

    @Test("Nothing cached yet reads as nil")
    func emptyCache() {
        let repository = makeRepository { _ in MockResponse(status: 500, json: "{}") }

        #expect(repository.cachedEvents() == nil)
    }

    @Test("A refresh still in flight at sign-out doesn't write the schedule back")
    func signOutDuringRefresh() async throws {
        let started = Gate()
        let release = Gate()
        let repository = makeRepository { _ in
            await started.open()
            await release.wait()
            return MockResponse(status: 200, json: Self.brunchJSON)
        }
        let refresh = Task { try await repository.refresh() }
        await started.wait()

        fence.endSession()
        repository.clear()
        await release.open()
        _ = try await refresh.value

        #expect(repository.cachedEvents() == nil)
    }
}
