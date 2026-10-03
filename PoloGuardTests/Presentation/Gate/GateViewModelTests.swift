import Foundation
import PoloData
import PoloDomain
import PoloMockServer
import PoloSecurity
import Testing
@testable import PoloGuard

@MainActor
struct GateViewModelTests {
    let scans = DemoScanGenerator()
    let eventId = UUID()
    let syncCalls = CallCounter()
    let unauthorizedCalls = CallCounter()

    func makeViewModel(
        scanLog: ScanLogSpy = ScanLogSpy(),
        revocations: RevocationStub = RevocationStub(passIds: [Demo.revokedPassId]),
        syncOutcome: SyncReport.Outcome = .completed
    ) -> GateViewModel {
        let syncCalls = syncCalls
        let unauthorizedCalls = unauthorizedCalls
        let eventId = eventId
        return GateViewModel(
            gateId: "main-gate",
            verifier: PassVerifier(issuerPublicKey: ClubKeys.demoIssuerPublicKey),
            revocations: revocations,
            scanLog: scanLog,
            sync: {
                syncCalls.record()
                return SyncReport(outcome: syncOutcome)
            },
            onUnauthorized: { unauthorizedCalls.record() },
            now: { Demo.now },
            makeEventId: { eventId }
        )
    }

    func payload(_ scenario: DemoScanGenerator.Scenario) throws -> String {
        try scans.payload(for: scenario, at: Demo.now)
    }

    @Test("A valid pass is allowed and recorded as an allowed scan at this gate")
    func validPassAllowed() async throws {
        let scanLog = ScanLogSpy()
        let viewModel = makeViewModel(scanLog: scanLog)

        await viewModel.handleScan(try payload(.valid))

        guard case .decided(.allow(let pass), isLogged: true) = viewModel.state else {
            Issue.record("Expected a logged allow, got \(viewModel.state)")
            return
        }
        #expect(pass.id == Demo.passId)
        let expected = ScanEvent(id: eventId, passId: Demo.passId, gateId: "main-gate", scannedAt: Demo.now, decision: .allowed)
        #expect(await scanLog.recorded == [expected])
    }

    @Test(
        "A rejected pass shows the deny reason and is recorded with it",
        arguments: [
            (DemoScanGenerator.Scenario.screenshot, DenyReason.staleCode),
            (.forgedIssuer, .invalidIssuerSignature),
            (.otherDevice, .invalidDeviceSignature),
            (.expired, .expired),
        ]
    )
    func rejectedPassDenied(scenario: DemoScanGenerator.Scenario, reason: DenyReason) async throws {
        let scanLog = ScanLogSpy()
        let viewModel = makeViewModel(scanLog: scanLog)

        await viewModel.handleScan(try payload(scenario))

        #expect(viewModel.state == .decided(.deny(reason), isLogged: true))
        #expect(await scanLog.recorded.map(\.decision) == [.denied(reason)])
        #expect(await scanLog.recorded.first?.passId == nil)
    }

    @Test("A pass on the locally cached revocation list is denied as revoked")
    func revokedPassDenied() async throws {
        let viewModel = makeViewModel(revocations: RevocationStub(passIds: [Demo.revokedPassId]))

        await viewModel.handleScan(try payload(.revoked))

        #expect(viewModel.state == .decided(.deny(.revoked), isLogged: true))
    }

    @Test("Each recorded scan triggers one sync")
    func recordedScanTriggersSync() async throws {
        let viewModel = makeViewModel()

        await viewModel.handleScan(try payload(.valid))

        #expect(syncCalls.count == 1)
    }

    @Test("Scans arriving while a result is shown are ignored until the next scan")
    func scansIgnoredWhileResultShown() async throws {
        let scanLog = ScanLogSpy()
        let viewModel = makeViewModel(scanLog: scanLog)

        await viewModel.handleScan(try payload(.valid))
        await viewModel.handleScan(try payload(.forgedIssuer))
        #expect(await scanLog.recorded.count == 1)
        #expect(allowedPass(viewModel)?.id == Demo.passId)

        viewModel.nextScan()
        #expect(viewModel.state == .scanning)
        await viewModel.handleScan(try payload(.forgedIssuer))
        #expect(await scanLog.recorded.count == 2)
    }

    @Test("An unreadable revocation list fails closed: no decision, nothing recorded, no sync")
    func unreadableRevocationsFailClosed() async throws {
        let scanLog = ScanLogSpy()
        let viewModel = makeViewModel(scanLog: scanLog, revocations: RevocationStub(fails: true))

        await viewModel.handleScan(try payload(.valid))

        #expect(viewModel.state == .revocationListUnavailable)
        #expect(await scanLog.recorded.isEmpty)
        #expect(syncCalls.count == 0)
    }

    @Test("A scan the log couldn't store still shows the decision, flagged as not logged, and isn't synced")
    func failedRecordIsFlagged() async throws {
        let viewModel = makeViewModel(scanLog: ScanLogSpy(fails: true))

        await viewModel.handleScan(try payload(.forgedIssuer))

        #expect(viewModel.state == .decided(.deny(.invalidIssuerSignature), isLogged: false))
        #expect(syncCalls.count == 0)
    }

    @Test("A sync rejected as unauthorized signs the guard out")
    func unauthorizedSyncSignsOut() async throws {
        let viewModel = makeViewModel(syncOutcome: .failed(.unauthorized))

        await viewModel.handleScan(try payload(.valid))

        #expect(unauthorizedCalls.count == 1)
    }

    @Test("Offline or server failures during sync keep the guard signed in", arguments: [SyncReport.Outcome.offline, .failed(.server(status: 500, code: nil))])
    func otherSyncFailuresKeepSession(outcome: SyncReport.Outcome) async throws {
        let viewModel = makeViewModel(syncOutcome: outcome)

        await viewModel.handleScan(try payload(.valid))

        #expect(unauthorizedCalls.count == 0)
    }

    private func allowedPass(_ viewModel: GateViewModel) -> Pass? {
        guard case .decided(.allow(let pass), _) = viewModel.state else { return nil }
        return pass
    }
}
