import Foundation
import PoloData
import PoloDomain
import PoloMockServer
import Testing

/// A class so `deinit` can remove each test's temporary directory — Swift Testing makes a fresh instance per test.
final class AnnouncementRepositoryTests {
    static let brunchJSON = #"""
    [{"id":"A77E0000-0011-4C5D-8E9F-000000000003","title":"New brunch menu","body":"Spring menu.","category":"members","publishedAt":"2026-10-03T09:00:00Z","pinned":false,"relatedEventId":"E7E1A000-0003-4C5D-8E9F-000000000005"}]
    """#
    static let urgentJSON = #"""
    [{"id":"A77E0000-0011-4C5D-8E9F-000000000001","title":"Field 2 closed","body":"Waterlogged.","category":"urgent","publishedAt":"2026-10-04T08:00:00Z","pinned":true}]
    """#

    let directory = FileManager.default.temporaryDirectory.appending(path: "AnnouncementRepositoryTests-\(UUID().uuidString)")
    let fence = SessionFence()
    let cache: FileValueStore<[Announcement]>

    init() {
        cache = FileValueStore(url: directory.appending(path: "announcements.json"))
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    func makeRepository(_ respond: @escaping @Sendable (MockRequest) async throws -> MockResponse) -> AnnouncementRepository {
        AnnouncementRepository(api: StubbedClient(respond: respond).client, cache: cache, fence: fence)
    }

    @Test("A refresh returns the feed and caches it for offline")
    func refreshCaches() async throws {
        let repository = makeRepository { _ in MockResponse(status: 200, json: Self.brunchJSON) }

        let announcements = try await repository.refresh()

        #expect(announcements.map(\.title) == ["New brunch menu"])
        #expect(repository.cachedAnnouncements() == announcements)
    }

    @Test("A new server list replaces the cached one")
    func serverListReplacesCache() async throws {
        _ = try await makeRepository { _ in MockResponse(status: 200, json: Self.brunchJSON) }.refresh()

        let repository = makeRepository { _ in MockResponse(status: 200, json: Self.urgentJSON) }
        _ = try await repository.refresh()

        #expect(repository.cachedAnnouncements()?.map(\.title) == ["Field 2 closed"])
    }

    @Test("Offline, the refresh fails and the cache stays")
    func offlineKeepsCache() async throws {
        let cached = try await makeRepository { _ in MockResponse(status: 200, json: Self.brunchJSON) }.refresh()
        let repository = makeRepository { _ in throw URLError(.notConnectedToInternet) }

        await #expect(throws: APIError.offline) {
            try await repository.refresh()
        }
        #expect(repository.cachedAnnouncements() == cached)
    }

    @Test("An unreadable server response leaves the cache untouched")
    func decodingErrorKeepsCache() async throws {
        let cached = try await makeRepository { _ in MockResponse(status: 200, json: Self.brunchJSON) }.refresh()
        let repository = makeRepository { _ in MockResponse(status: 200, json: #"[{"id":"x"}]"#) }

        await #expect(throws: APIError.decoding) {
            try await repository.refresh()
        }
        #expect(repository.cachedAnnouncements() == cached)
    }

    @Test("Clearing forgets the cached feed")
    func clearDeletesCache() async throws {
        let repository = makeRepository { _ in MockResponse(status: 200, json: Self.brunchJSON) }
        _ = try await repository.refresh()

        repository.clear()

        #expect(repository.cachedAnnouncements() == nil)
    }

    @Test("Nothing cached yet reads as nil")
    func emptyCache() {
        let repository = makeRepository { _ in MockResponse(status: 500, json: "{}") }

        #expect(repository.cachedAnnouncements() == nil)
    }

    @Test("A refresh still in flight at sign-out doesn't write the feed back")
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

        #expect(repository.cachedAnnouncements() == nil)
    }
}
