import Foundation
@testable import PoloData
import PoloDomain
import Testing

struct ScanLogRepositoryTests {
    let store: PoloStore

    init() throws {
        store = try PoloStore(inMemory: true)
    }

    @Test("A recorded scan is listed as pending")
    func recordedScanIsPending() async throws {
        let event = ScanEvent.fixture()

        try await store.scanLog.record(event)

        #expect(try await store.scanLog.recent(limit: 10) == [ScanLogEntry(event: event, syncState: .pending)])
        #expect(try await store.scanLog.pendingCount() == 1)
    }

    @Test("Recording the same idempotency key twice stores it once")
    func recordIsIdempotent() async throws {
        let event = ScanEvent.fixture()

        try await store.scanLog.record(event)
        try await store.scanLog.record(event)

        #expect(try await store.scanLog.recent(limit: 10).count == 1)
    }

    @Test("Re-recording a synced scan keeps it synced")
    func rerecordKeepsSyncState() async throws {
        let event = ScanEvent.fixture()
        let syncedAt = Date(timeIntervalSinceReferenceDate: 900_000_000)
        try await store.scanLog.record(event)
        try await store.local.markSynced([event.id], at: syncedAt)

        try await store.scanLog.record(event)

        #expect(try await store.scanLog.recent(limit: 1).first?.syncState == .synced(at: syncedAt))
        #expect(try await store.scanLog.pendingCount() == 0)
    }

    @Test("Recent scans come newest first, up to the limit")
    func recentIsNewestFirstAndLimited() async throws {
        let events = (0..<3).map { ScanEvent.fixture(offset: Double($0)) }
        for event in events.shuffled() {
            try await store.scanLog.record(event)
        }

        let recent = try await store.scanLog.recent(limit: 2)

        #expect(recent.map(\.event) == [events[2], events[1]])
    }

    @Test("A denied scan with no readable pass id round-trips through the store")
    func deniedScanRoundTrips() async throws {
        let event = ScanEvent.fixture(passId: nil, decision: .denied(.revoked))

        try await store.scanLog.record(event)

        #expect(try await store.scanLog.recent(limit: 1).first?.event == event)
    }

    @Test("A fresh store has no revocations")
    func freshStoreHasNoRevocations() async throws {
        #expect(try await store.revocations.revokedPassIds().isEmpty)
    }
}
