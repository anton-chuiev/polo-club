import Foundation
import PoloDomain

/// Brings the guard device and the server together: pulls revocations, then pushes the scan outbox.
///
/// Runs are single-flight — a caller arriving while a run is in progress awaits that run's report
/// instead of starting another, so a timer tick and a manual "Sync now" never upload the same batch twice.
public actor SyncEngine {
    public typealias Sleep = @Sendable (Duration) async throws -> Void

    private let api: any APIClient
    private let store: LocalStore
    private let batchSize: Int
    private let retryPolicy: RetryPolicy
    private let sleep: Sleep
    private let now: @Sendable () -> Date

    private var currentRun: Task<SyncReport, Never>?
    private var loop: Task<Void, Never>?
    private var consecutiveFailures = 0
    private var subscribers: [UUID: AsyncStream<SyncReport>.Continuation] = [:]

    /// - Parameters:
    ///   - clock: what the periodic loop sleeps on — inject a test clock to control it.
    ///   - now: timestamps scans as synced.
    public init<C: Clock>(
        api: any APIClient,
        store: PoloStore,
        batchSize: Int = 50,
        retryPolicy: RetryPolicy = RetryPolicy(),
        clock: C = ContinuousClock(),
        now: @escaping @Sendable () -> Date = Date.init
    ) where C.Duration == Duration {
        self.init(api: api, store: store, batchSize: batchSize, retryPolicy: retryPolicy, now: now) {
            try await clock.sleep(for: $0)
        }
    }

    init(
        api: any APIClient,
        store: PoloStore,
        batchSize: Int = 50,
        retryPolicy: RetryPolicy = RetryPolicy(),
        now: @escaping @Sendable () -> Date = Date.init,
        sleep: @escaping Sleep
    ) {
        self.api = api
        self.store = store.local
        self.batchSize = batchSize
        self.retryPolicy = retryPolicy
        self.now = now
        self.sleep = sleep
    }

    public func syncNow() async -> SyncReport {
        if let currentRun {
            return await currentRun.value
        }
        let run = Task { await self.run() }
        currentRun = run
        let report = await run.value
        if currentRun == run {
            currentRun = nil
        }
        // Published once per run: callers that joined it above return without publishing again.
        for subscriber in subscribers.values {
            subscriber.yield(report)
        }
        return report
    }

    /// Every finished run's report, whoever started it (the periodic loop, a scan, a manual sync).
    /// Each call returns its own stream; it ends when the caller stops iterating it.
    public func reports() -> AsyncStream<SyncReport> {
        let (stream, continuation) = AsyncStream.makeStream(of: SyncReport.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        subscribers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeSubscriber(id) }
        }
        return stream
    }

    private func removeSubscriber(_ id: UUID) {
        subscribers[id] = nil
    }

    /// Syncs now and then every `interval`; after failed runs it waits per `retryPolicy` instead.
    /// The loop holds the engine weakly, so an engine dropped without `stop()` is released and its loop ends.
    public func start(interval: Duration = .seconds(30)) {
        guard loop == nil else { return }
        let sleep = sleep
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let delay = await self?.syncAndPlanNext(interval: interval) else { return }
                do {
                    try await sleep(delay)
                } catch {
                    return
                }
            }
        }
    }

    /// Stops future runs. A run already in progress finishes and saves its results.
    public func stop() {
        loop?.cancel()
        loop = nil
    }

    // MARK: - Run

    private func run() async -> SyncReport {
        var report = SyncReport()
        do {
            // Revocations first: they protect the gate, the log can wait.
            report.revocationsAdded = try await pullRevocations()
            report.eventsUploaded = try await pushOutbox()
        } catch let error as APIError {
            report.outcome = error == .offline ? .offline : .failed(error)
        } catch {
            report.outcome = .storageFailed
        }
        return report
    }

    private func pullRevocations() async throws -> Int {
        let local = try await store.revokedPassIds()
        let localCursor = try await store.revocationCursor()
        let delta = try await api.send(PoloAPI.revocations(since: localCursor))

        var resolution = ConflictResolver.resolve(delta: delta, local: local, localCursor: localCursor)
        if resolution == .refetchFromStart {
            let full = try await api.send(PoloAPI.revocations(since: 0))
            resolution = .store(passIds: full.passIds, cursor: full.cursor)
        }
        guard case .store(let passIds, let cursor) = resolution else { return 0 }
        try await store.replaceRevocations(with: passIds, cursor: cursor)
        return passIds.subtracting(local).count
    }

    private func pushOutbox() async throws -> Int {
        var uploaded = 0
        while true {
            let batch = try await store.pendingScans(limit: batchSize)
            guard !batch.isEmpty else { break }
            let batchIds = Set(batch.map(\.id))

            let result = try await api.send(PoloAPI.uploadScanEvents(batch))

            let synced = ConflictResolver.syncedEventIds(result).intersection(batchIds)
            try await store.markSynced(synced, at: now())
            uploaded += synced.count
            // Ids the server left out stay pending; stop rather than resend the same batch forever.
            guard !synced.isEmpty else { break }
        }
        return uploaded
    }

    private func syncAndPlanNext(interval: Duration) async -> Duration {
        let report = await syncNow()
        switch report.outcome {
        case .completed, .offline:
            consecutiveFailures = 0
            return interval
        case .failed, .storageFailed:
            consecutiveFailures += 1
            return retryPolicy.delay(afterFailures: consecutiveFailures)
        }
    }
}
