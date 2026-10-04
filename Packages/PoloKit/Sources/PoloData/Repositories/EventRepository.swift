import Foundation
import PoloDomain

/// The club schedule, cached so it shows offline. The server's list always replaces the cache whole — no merge.
public struct EventRepository: Sendable {
    private let api: any APIClient
    private let cache: any ValueStore<[ClubEvent]>
    private let fence: SessionFence

    public init(api: any APIClient, cache: any ValueStore<[ClubEvent]>, fence: SessionFence) {
        self.api = api
        self.cache = cache
        self.fence = fence
    }

    /// The last schedule fetched on this device; `nil` when there is none or it can't be read.
    public func cachedEvents() -> [ClubEvent]? {
        try? cache.load()
    }

    /// Fetches the upcoming events and caches them. Any failure leaves the cache as it was.
    public func refresh() async throws(APIError) -> [ClubEvent] {
        let generation = fence.current()
        let events = try await api.send(PoloAPI.events)
        // Best effort: without the cache the schedule still shows now, just not after an offline relaunch.
        // Not after a sign-out that happened while the request was in flight: it has already cleared the cache.
        fence.save(ifStill: generation) { try? cache.save(events) }
        return events
    }

    /// Sign-out (after `SessionFence.endSession()`): the next member on this device starts without a cached schedule.
    public func clear() {
        try? cache.delete()
    }
}
