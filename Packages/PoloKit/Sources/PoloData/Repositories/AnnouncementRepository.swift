import Foundation
import PoloDomain

/// The club's announcements, cached so the Updates feed shows offline. The server's list always replaces the cache whole — no merge.
public struct AnnouncementRepository: Sendable {
    private let api: any APIClient
    private let cache: any ValueStore<[Announcement]>

    public init(api: any APIClient, cache: any ValueStore<[Announcement]>) {
        self.api = api
        self.cache = cache
    }

    /// The last feed fetched on this device; `nil` when there is none or it can't be read.
    public func cachedAnnouncements() -> [Announcement]? {
        try? cache.load()
    }

    /// Fetches the feed and caches it. Any failure leaves the cache as it was.
    public func refresh() async throws(APIError) -> [Announcement] {
        let announcements = try await api.send(PoloAPI.announcements)
        // Best effort: without the cache the feed still shows now, just not after an offline relaunch.
        try? cache.save(announcements)
        return announcements
    }

    /// Sign-out: the next member on this device starts without a cached feed.
    public func clear() {
        try? cache.delete()
    }
}
