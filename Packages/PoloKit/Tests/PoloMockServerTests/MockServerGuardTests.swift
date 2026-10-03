import Foundation
import PoloData
import PoloDomain
import Testing
@testable import PoloMockServer

struct MockServerGuardTests {
    let server = MockServer()

    private func scanEventJSON(id: UUID) -> String {
        #"{"id":"\#(id.uuidString)","passId":"\#(Demo.passId.uuidString)","gateId":"main-gate","scannedAt":"2026-10-03T10:00:15Z","decision":"denied","denyReason":"revoked"}"#
    }

    @Test("Re-uploading an event id reports it as a duplicate and stores it once")
    func scanUploadIsIdempotent() async throws {
        let id = UUID()
        let body = #"{"events":[\#(scanEventJSON(id: id))]}"#

        let first = try await server.send("POST", "/scan-events", token: Demo.guardToken, json: body)
        let second = try await server.send("POST", "/scan-events", token: Demo.guardToken, json: body)

        #expect(try first.decoded(ScanUploadResultDTO.self).accepted == [id])
        #expect(try second.decoded(ScanUploadResultDTO.self).duplicates == [id])
        let stored = await server.storedScanEvents
        #expect(stored.map(\.id) == [id])
        #expect(stored.first?.decision == .denied(.revoked))
    }

    @Test("An event with an unknown deny reason rejects the batch")
    func rejectsUnknownDenyReason() async throws {
        let event = scanEventJSON(id: UUID()).replacingOccurrences(of: "revoked", with: "bribed")

        let response = try await server.send("POST", "/scan-events", token: Demo.guardToken, json: #"{"events":[\#(event)]}"#)

        #expect(response.status == 400)
        #expect(await server.storedScanEvents.isEmpty)
    }

    @Test("Revocations are returned only after the client's cursor")
    func revocationsAfterCursor() async throws {
        var seed = MockSeed.demo
        seed.revokedPassIds = []
        let server = MockServer(seed: seed)
        let first = UUID()
        let second = UUID()
        await server.revoke(passId: first)
        await server.revoke(passId: second)

        let all = try await server.send("GET", "/revocations", query: ["since": "0"], token: Demo.guardToken)
        let newer = try await server.send("GET", "/revocations", query: ["since": "1"], token: Demo.guardToken)
        let none = try await server.send("GET", "/revocations", query: ["since": "2"], token: Demo.guardToken)

        #expect(try all.decoded(RevocationListDTO.self).passIds == [first, second])
        #expect(try newer.decoded(RevocationListDTO.self).passIds == [second])
        #expect(try none.decoded(RevocationListDTO.self).passIds.isEmpty)
        #expect(try none.decoded(RevocationListDTO.self).cursor == 2)
    }

    @Test("Passes revoked in the seed are served from the first revocation pull")
    func seededRevocations() async throws {
        let response = try await server.send("GET", "/revocations", query: ["since": "0"], token: Demo.guardToken)

        let list = try response.decoded(RevocationListDTO.self)
        #expect(list.passIds == [Demo.revokedPassId])
        #expect(list.cursor == 1)
    }
}
