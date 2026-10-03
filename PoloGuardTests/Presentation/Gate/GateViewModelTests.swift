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
    let syncCalls = CallCounter()

    func makeViewModel(
        scanLog: ScanLogSpy = ScanLogSpy(),
        revocations: RevocationStub = RevocationStub(passIds: [Demo.revokedPassId])
    ) -> GateViewModel {
        let syncCalls = syncCalls
        let gate = GateDecision(
            verifier: PassVerifier(issuerPublicKey: ClubKeys.demoIssuerPublicKey),
            revocations: revocations,
            scanLog: scanLog,
            reentryWindow: 600
        )
        return GateViewModel(
            gateId: "main-gate",
            gate: gate,
            scanLog: scanLog,
            sync: { syncCalls.record() },
            now: { Demo.now }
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

        #expect(decision(viewModel)?.pass?.id == Demo.passId)
        let recorded = try #require(await scanLog.recorded.first)
        #expect(recorded.passId == Demo.passId)
        #expect(recorded.gateId == "main-gate")
        #expect(recorded.scannedAt == Demo.now)
        #expect(recorded.decision == .allowed)
    }

    @Test(
        "A rejected pass shows the deny reason and is recorded with it",
        arguments: [
            (DemoScanGenerator.Scenario.screenshot, DenyReason.staleCode),
            (.forgedIssuer, .invalidIssuerSignature),
            (.otherDevice, .invalidDeviceSignature),
            (.expired, .expired),
            (.revoked, .revoked),
        ]
    )
    func rejectedPassDenied(scenario: DemoScanGenerator.Scenario, reason: DenyReason) async throws {
        let scanLog = ScanLogSpy()
        let viewModel = makeViewModel(scanLog: scanLog)

        await viewModel.handleScan(try payload(scenario))

        #expect(decision(viewModel).map(ScanDecision.init) == .denied(reason))
        #expect(await scanLog.recorded.map(\.decision) == [.denied(reason)])
    }

    @Test("A genuine pass refused for how it was shown is logged with its id", arguments: [
        DemoScanGenerator.Scenario.screenshot, .otherDevice,
    ])
    func genuineDenialKeepsPassId(scenario: DemoScanGenerator.Scenario) async throws {
        let scanLog = ScanLogSpy()

        await makeViewModel(scanLog: scanLog).handleScan(try payload(scenario))

        #expect(await scanLog.recorded.first?.passId == Demo.passId)
    }

    @Test("A forged code is logged without a pass id — nothing in it can be trusted")
    func forgedCodeHasNoPassId() async throws {
        let scanLog = ScanLogSpy()

        await makeViewModel(scanLog: scanLog).handleScan(try payload(.forgedIssuer))

        let recorded = try #require(await scanLog.recorded.first)
        #expect(recorded.passId == nil)
    }

    // MARK: - Anti-passback

    @Test("The same pass scanned again within the window is refused, showing the earlier entry")
    func reentryRefused() async throws {
        let scanLog = ScanLogSpy()
        let viewModel = makeViewModel(scanLog: scanLog)
        await viewModel.handleScan(try payload(.valid))
        viewModel.nextScan()

        await viewModel.handleScan(try payload(.valid))

        let first = try #require(await scanLog.recorded.first)
        guard case .decided(let verdict, isLogged: true) = viewModel.state else {
            Issue.record("Expected a logged decision, got \(viewModel.state)")
            return
        }
        #expect(ScanDecision(verdict.decision) == .denied(.alreadyEntered))
        #expect(verdict.earlierEntry == first)
        #expect(await scanLog.recorded.last?.passId == Demo.passId)
    }

    @Test("An entry older than the window doesn't block the pass")
    func entryAfterWindowAllowed() async throws {
        let earlier = ScanEvent(
            id: UUID(), passId: Demo.passId, gateId: "main-gate",
            scannedAt: Demo.now.addingTimeInterval(-601), decision: .allowed
        )
        let viewModel = makeViewModel(scanLog: ScanLogSpy(recorded: [earlier]))

        await viewModel.handleScan(try payload(.valid))

        #expect(decision(viewModel).map(ScanDecision.init) == .allowed)
    }

    // MARK: - Pipeline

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
        #expect(decision(viewModel)?.pass?.id == Demo.passId)

        viewModel.nextScan()
        #expect(viewModel.state == .scanning)
        await viewModel.handleScan(try payload(.forgedIssuer))
        #expect(await scanLog.recorded.count == 2)
    }

    @Test("Unreadable local data fails closed: no decision, nothing recorded, no sync")
    func unreadableDataFailsClosed() async throws {
        let unreadableRevocations = makeViewModel(revocations: RevocationStub(fails: true))
        let unreadableLog = makeViewModel(scanLog: ScanLogSpy(failsReads: true))

        await unreadableRevocations.handleScan(try payload(.valid))
        await unreadableLog.handleScan(try payload(.valid))

        #expect(unreadableRevocations.state == .cannotVerify)
        #expect(unreadableLog.state == .cannotVerify)
        #expect(syncCalls.count == 0)
    }

    @Test("A scan the log couldn't store still shows the decision, flagged as not logged, and isn't synced")
    func failedRecordIsFlagged() async throws {
        let viewModel = makeViewModel(scanLog: ScanLogSpy(fails: true))

        await viewModel.handleScan(try payload(.forgedIssuer))

        #expect(viewModel.state == .decided(GateVerdict(decision: .deny(.invalidIssuerSignature, pass: nil)), isLogged: false))
        #expect(syncCalls.count == 0)
    }

    private func decision(_ viewModel: GateViewModel) -> AccessDecision? {
        guard case .decided(let verdict, _) = viewModel.state else { return nil }
        return verdict.decision
    }
}
