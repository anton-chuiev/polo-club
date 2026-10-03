import Foundation
import PoloDesign
import PoloDomain
import Testing
@testable import PoloGuard

@MainActor
struct ScanLogRowContentTests {
    func entry(passId: UUID?, decision: ScanDecision, syncState: ScanLogEntry.SyncState = .pending) -> ScanLogEntry {
        ScanLogEntry(
            event: ScanEvent(id: UUID(), passId: passId, gateId: "main-gate", scannedAt: Demo.now, decision: decision),
            syncState: syncState
        )
    }

    @Test("A denied scan is titled by its reason and names the pass")
    func deniedRow() {
        let row = ScanLogRowContent(entry(passId: Demo.passId, decision: .denied(.alreadyEntered)))

        #expect(row.chip == .denied)
        #expect(row.title == "Already entered")
        #expect(row.detail.hasSuffix("main-gate · Pass A1B2C3D4"))
        #expect(!row.isSynced)
    }

    @Test("A scan with no trusted pass id says so; a synced one is marked synced")
    func unknownPassSynced() {
        let row = ScanLogRowContent(entry(passId: nil, decision: .allowed, syncState: .synced(at: Demo.now)))

        #expect(row.chip == .allowed)
        #expect(row.detail.hasSuffix("Unknown pass"))
        #expect(row.isSynced)
    }
}
