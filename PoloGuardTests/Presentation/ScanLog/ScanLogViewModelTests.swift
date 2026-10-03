import Foundation
import PoloDomain
import Testing
@testable import PoloGuard

@MainActor
struct ScanLogViewModelTests {
    @Test("Loading lists the recent scans, newest first, up to the limit")
    func loadsRecent() async {
        let scans = (0..<3).map {
            ScanEvent(id: UUID(), passId: nil, gateId: "main-gate", scannedAt: Demo.now.addingTimeInterval(Double($0)), decision: .allowed)
        }
        let viewModel = ScanLogViewModel(scanLog: ScanLogSpy(recorded: scans), limit: 2)

        await viewModel.load()

        #expect(viewModel.state == .loaded([scans[2], scans[1]].map { ScanLogEntry(event: $0, syncState: .pending) }))
    }

    @Test("An unreadable log shows the failure")
    func unreadableLog() async {
        let viewModel = ScanLogViewModel(scanLog: ScanLogSpy(failsReads: true))

        await viewModel.load()

        #expect(viewModel.state == .failed)
    }
}
