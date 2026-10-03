import Foundation
import PoloData
import PoloDomain
import PoloMockServer
import Testing

/// `SyncEngine` → `HTTPAPIClient` → `MockURLProtocol` → `MockServer`, with a real (in-memory) SwiftData store.
struct SyncIntegrationTests {
    let server = MockServer()
    let auth = AuthSession()
    let store: PoloStore

    init() throws {
        store = try PoloStore(inMemory: true)
    }

    func signedInEngine() async throws -> SyncEngine {
        let client = HTTPAPIClient(session: server.makeSession(), baseURL: URL(string: "https://api.poloclub.test")!, auth: auth)
        let session = try await client.send(PoloAPI.guardSession(gateId: "main-gate", pin: "4321"))
        await auth.start(session.tokens)
        return SyncEngine(api: client, store: store)
    }

    @Test("Scans recorded offline reach the server once connectivity returns")
    func offlineScansUploadLater() async throws {
        let engine = try await signedInEngine()
        let events = [ScanEvent.fixture(offset: 0), .fixture(offset: 1, decision: .denied(.staleCode))]
        await server.setOffline(true)
        for event in events {
            try await store.scanLog.record(event)
        }

        #expect(await engine.syncNow().outcome == .offline)
        #expect(try await store.scanLog.pendingCount() == 2)

        await server.setOffline(false)
        #expect(await engine.syncNow().outcome == .completed)
        #expect(try await store.scanLog.pendingCount() == 0)
        #expect(await server.storedScanEvents == events)
    }

    @Test("A pass revoked on the server is denied offline after the next sync")
    func revocationReachesDevice() async throws {
        let engine = try await signedInEngine()
        let passId = UUID(uuidString: "A1B2C3D4-0002-4E5F-8A9B-000000000001")!

        await server.revoke(passId: passId)
        _ = await engine.syncNow()

        #expect(try await store.revocations.revokedPassIds().contains(passId))
    }
}
