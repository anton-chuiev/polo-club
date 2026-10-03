import Foundation
import PoloData
import PoloDomain
import Testing
@testable import PoloGuard

@MainActor
struct SyncStatusViewModelTests {
    let unauthorizedCalls = CallCounter()

    /// Runs the view model over `reports`; returns once it has handled them all (or stopped early).
    func run(_ reports: [SyncReport], scanLog: ScanLogSpy = ScanLogSpy()) async -> SyncStatusViewModel {
        let (stream, continuation) = AsyncStream.makeStream(of: SyncReport.self)
        reports.forEach { continuation.yield($0) }
        continuation.finish()
        let unauthorizedCalls = unauthorizedCalls
        let viewModel = SyncStatusViewModel(
            reports: { stream },
            scanLog: scanLog,
            onUnauthorized: { unauthorizedCalls.record() },
            now: { Demo.now }
        )
        await viewModel.run()
        return viewModel
    }

    func scan() -> ScanEvent {
        ScanEvent(id: UUID(), passId: Demo.passId, gateId: "main-gate", scannedAt: Demo.now, decision: .allowed)
    }

    @Test("There's no status before the first run reports")
    func noStatusBeforeFirstReport() async {
        #expect(await run([]).status == nil)
    }

    @Test("Each report updates the status with the scans still pending")
    func reportUpdatesStatus() async {
        let scanLog = ScanLogSpy(recorded: [scan(), scan()])

        let viewModel = await run([SyncReport(outcome: .completed), SyncReport(outcome: .offline)], scanLog: scanLog)

        #expect(viewModel.status == .init(outcome: .offline, pendingCount: 2, reportedAt: Demo.now))
    }

    @Test("An unreadable log still shows the outcome, without a count")
    func unreadableLogOmitsCount() async {
        let viewModel = await run([SyncReport(outcome: .offline)], scanLog: ScanLogSpy(failsReads: true))

        #expect(viewModel.status?.outcome == .offline)
        #expect(viewModel.status?.pendingCount == nil)
    }

    @Test("A run rejected as unauthorized signs the guard out and stops following")
    func unauthorizedSignsOut() async {
        let viewModel = await run([SyncReport(outcome: .failed(.unauthorized)), SyncReport(outcome: .completed)])

        #expect(unauthorizedCalls.count == 1)
        #expect(viewModel.status == nil)
    }

    @Test("Offline and server failures keep the guard signed in", arguments: [
        SyncReport.Outcome.offline, .failed(.server(status: 500, code: nil)), .storageFailed,
    ])
    func otherFailuresKeepSession(outcome: SyncReport.Outcome) async {
        _ = await run([SyncReport(outcome: outcome)])

        #expect(unauthorizedCalls.count == 0)
    }
}
