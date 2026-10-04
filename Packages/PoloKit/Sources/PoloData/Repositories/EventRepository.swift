import Foundation
import PoloDomain

/// The club schedule, cached so it shows offline. The server's list always replaces the cache whole — no merge.
public struct EventRepository: Sendable {
    private let api: any APIClient
    private let cache: any ValueStore<[ClubEvent]>

    public init(api: any APIClient, cache: any ValueStore<[ClubEvent]>) {
        self.api = api
        self.cache = cache
    }

    /// The last schedule fetched on this device; `nil` when there is none or it can't be read.
    public func cachedEvents() -> [ClubEvent]? {
        try? cache.load()
    }

    /// Fetches the upcoming events and caches them. Any failure leaves the cache as it was.
    public func refresh() async throws(APIError) -> [ClubEvent] {
        let events = try await api.send(PoloAPI.events)
        // Best effort: without the cache the schedule still shows now, just not after an offline relaunch.
        try? cache.save(events)
        return events
    }

    /// Sign-out: the next member on this device starts without a cached schedule.
    public func clear() {
        try? cache.delete()
    }
}
