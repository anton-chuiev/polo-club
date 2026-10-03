import Foundation
@testable import PoloData
import PoloDomain
import PoloMockServer
import Testing

struct SyncEngineTests {
    let store: PoloStore
    let syncedAt = Date(timeIntervalSinceReferenceDate: 900_000_000)

    init() throws {
        store = try PoloStore(inMemory: true)
    }

    func makeEngine(
        _ stub: StubbedClient,
        batchSize: Int = 50,
        sleep: @escaping SyncEngine.Sleep = { _ in }
    ) -> SyncEngine {
        let syncedAt = syncedAt
        return SyncEngine(api: stub.client, store: store, batchSize: batchSize, now: { syncedAt }, sleep: sleep)
    }

    func record(_ events: [ScanEvent]) async throws {
        for event in events {
            try await store.scanLog.record(event)
        }
    }

    // MARK: - Happy path

    @Test("A sync pulls revocations from the stored cursor, then uploads pending scans")
    func pullsThenPushes() async throws {
        let known = UUID()
        let revoked = UUID()
        try await store.local.replaceRevocations(with: [known], cursor: 3)
        let events = [ScanEvent.fixture(offset: 0), .fixture(offset: 1)]
        try await record(events)
        let stub = StubbedClient { request in
            request.path == "/revocations" ? SyncWire.revocations([revoked], cursor: 4) : SyncWire.acceptAll(request)
        }

        let report = await makeEngine(stub).syncNow()

        #expect(report == SyncReport(revocationsAdded: 1, eventsUploaded: 2, outcome: .completed))
        #expect(await stub.recorder.requests.map(\.path) == ["/revocations", "/scan-events"])
        #expect(await stub.requests(to: "/revocations").first?.query == ["since": "3"])
        #expect(try await store.revocations.revokedPassIds() == [known, revoked])
        #expect(try await store.scanLog.pendingCount() == 0)
    }

    @Test("Scans are uploaded oldest first and stamped with the sync time")
    func uploadsOldestFirst() async throws {
        let events = [ScanEvent.fixture(offset: 2), .fixture(offset: 0), .fixture(offset: 1)]
        try await record(events)
        let stub = StubbedClient { request in
            request.path == "/revocations" ? SyncWire.revocations(cursor: 0) : SyncWire.acceptAll(request)
        }

        _ = await makeEngine(stub).syncNow()

        let upload = try #require(await stub.requests(to: "/scan-events").first)
        #expect(SyncWire.uploadedIds(upload) == [events[1].id, events[2].id, events[0].id])
        #expect(try await store.scanLog.recent(limit: 3).allSatisfy { $0.syncState == .synced(at: syncedAt) })
    }

    @Test("Duplicates count as synced; ids the server left out stay pending")
    func duplicatesSyncedMissingPending() async throws {
        let accepted = ScanEvent.fixture(offset: 0)
        let duplicate = ScanEvent.fixture(offset: 1)
        let missing = ScanEvent.fixture(offset: 2)
        try await record([accepted, duplicate, missing])
        let stub = StubbedClient { request in
            request.path == "/revocations"
                ? SyncWire.revocations(cursor: 0)
                : SyncWire.uploadResult(accepted: [accepted.id], duplicates: [duplicate.id])
        }

        let report = await makeEngine(stub).syncNow()

        #expect(report.eventsUploaded == 2)
        let pending = try await store.scanLog.recent(limit: 3).filter { $0.syncState == .pending }
        #expect(pending.map(\.id) == [missing.id])
    }

    @Test("Pending scans are uploaded in batches")
    func uploadsInBatches() async throws {
        try await record((0..<120).map { ScanEvent.fixture(offset: Double($0)) })
        let stub = StubbedClient { request in
            request.path == "/revocations" ? SyncWire.revocations(cursor: 0) : SyncWire.acceptAll(request)
        }

        let report = await makeEngine(stub, batchSize: 50).syncNow()

        let uploads = await stub.requests(to: "/scan-events")
        #expect(uploads.map { SyncWire.uploadedIds($0).count } == [50, 50, 20])
        #expect(report.eventsUploaded == 120)
        #expect(try await store.scanLog.pendingCount() == 0)
    }

    @Test("With nothing pending, a sync only pulls revocations")
    func emptyOutboxSkipsUpload() async throws {
        let stub = StubbedClient { _ in SyncWire.revocations(cursor: 0) }

        let report = await makeEngine(stub).syncNow()

        #expect(report == SyncReport(outcome: .completed))
        #expect(await stub.recorder.requests.map(\.path) == ["/revocations"])
    }

    // MARK: - Conflict resolution

    @Test("When the server's revocation cursor went backwards, the local list is replaced by a full refetch")
    func serverResetReplacesRevocations() async throws {
        let stale = UUID()
        let current = UUID()
        try await store.local.replaceRevocations(with: [stale], cursor: 5)
        let stub = StubbedClient { _ in SyncWire.revocations([current], cursor: 1) }

        _ = await makeEngine(stub).syncNow()

        #expect(await stub.requests(to: "/revocations").map(\.query) == [["since": "5"], ["since": "0"]])
        #expect(try await store.revocations.revokedPassIds() == [current])
    }

    // MARK: - Failures

    @Test("Offline: the run reports offline and nothing changes locally")
    func offlineChangesNothing() async throws {
        try await store.local.replaceRevocations(with: [], cursor: 2)
        try await record([.fixture()])
        let stub = StubbedClient { _ in throw URLError(.notConnectedToInternet) }

        let report = await makeEngine(stub).syncNow()

        #expect(report.outcome == .offline)
        #expect(try await store.scanLog.pendingCount() == 1)
        #expect(try await store.local.revocationCursor() == 2)
    }

    @Test("Losing the connection after the revocation pull keeps what was pulled and the pending scans")
    func offlineMidRunKeepsPartialProgress() async throws {
        let revoked = UUID()
        try await record([.fixture()])
        let stub = StubbedClient { request in
            guard request.path == "/revocations" else { throw URLError(.networkConnectionLost) }
            return SyncWire.revocations([revoked], cursor: 1)
        }

        let report = await makeEngine(stub).syncNow()

        #expect(report == SyncReport(revocationsAdded: 1, outcome: .offline))
        #expect(try await store.revocations.revokedPassIds() == [revoked])
        #expect(try await store.scanLog.pendingCount() == 1)
    }

    @Test("A server error fails the run and keeps the scans pending")
    func serverErrorKeepsScans() async throws {
        try await record([.fixture()])
        let stub = StubbedClient { request in
            request.path == "/revocations"
                ? SyncWire.revocations(cursor: 0)
                : .error(status: 503, code: "unavailable", message: "Try later.")
        }

        let report = await makeEngine(stub).syncNow()

        #expect(report.outcome == .failed(.server(status: 503, code: "unavailable")))
        #expect(try await store.scanLog.pendingCount() == 1)
    }

    // MARK: - Concurrency

    @Test("Concurrent syncs upload each scan exactly once")
    func concurrentSyncsUploadOnce() async throws {
        let events = (0..<3).map { ScanEvent.fixture(offset: Double($0)) }
        try await record(events)
        let stub = StubbedClient { request in
            request.path == "/revocations" ? SyncWire.revocations(cursor: 0) : SyncWire.acceptAll(request)
        }
        let engine = makeEngine(stub)

        await withTaskGroup { group in
            for _ in 0..<5 {
                group.addTask { _ = await engine.syncNow() }
            }
        }

        let uploaded = await stub.requests(to: "/scan-events").flatMap(SyncWire.uploadedIds)
        #expect(uploaded.sorted { $0.uuidString < $1.uuidString } == events.map(\.id).sorted { $0.uuidString < $1.uuidString })
    }

    @Test("Every subscriber receives each run's report")
    func publishesReportsToSubscribers() async throws {
        try await record([.fixture()])
        let stub = StubbedClient { request in
            request.path == "/revocations" ? SyncWire.revocations([UUID()], cursor: 1) : SyncWire.acceptAll(request)
        }
        let engine = makeEngine(stub)
        var first = await engine.reports().makeAsyncIterator()
        var second = await engine.reports().makeAsyncIterator()

        let report = await engine.syncNow()

        #expect(report == SyncReport(revocationsAdded: 1, eventsUploaded: 1, outcome: .completed))
        #expect(await first.next() == report)
        #expect(await second.next() == report)
    }

    @Test("The periodic loop backs off after failed runs and returns to the interval after a success")
    func loopBacksOffThenRecovers() async throws {
        let sleeper = ManualSleeper()
        let calls = RequestCounter()
        let flaky = StubbedClient { _ in
            await calls.increment() <= 2
                ? .error(status: 500, code: "boom", message: "Server error.")
                : SyncWire.revocations(cursor: 0)
        }
        let engine = SyncEngine(
            api: flaky.client,
            store: store,
            retryPolicy: RetryPolicy(initialDelay: .seconds(60), maxDelay: .seconds(600)),
            sleep: { await sleeper.sleep(for: $0) }
        )

        await engine.start(interval: .seconds(30))
        for completed in 1...2 {
            await sleeper.waitForRequests(completed)
            await sleeper.advance()
        }
        await sleeper.waitForRequests(3)
        await engine.stop()
        await sleeper.advance()

        #expect(await sleeper.requested == [.seconds(60), .seconds(120), .seconds(30)])
    }

    @Test("A started engine dropped without stop is released, ending its loop")
    func droppedEngineIsReleased() async throws {
        let sleeper = ManualSleeper()
        let stub = StubbedClient { _ in SyncWire.revocations(cursor: 0) }
        var engine: SyncEngine? = SyncEngine(api: stub.client, store: store, sleep: { await sleeper.sleep(for: $0) })
        weak let released = engine

        await engine?.start()
        await sleeper.waitForRequests(1)
        engine = nil
        await sleeper.advance()

        #expect(released == nil)
    }
}

actor RequestCounter {
    private var count = 0

    /// The new count.
    func increment() -> Int {
        count += 1
        return count
    }
}
