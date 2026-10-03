import Foundation
import Observation
import PoloData
import PoloDomain

/// Follows every sync run — periodic, after a scan, or after the demo Offline toggle — for the gate's banner,
/// and signs the guard out when the server rejects the session.
@Observable
final class SyncStatusViewModel {
    struct Status: Equatable {
        let outcome: SyncReport.Outcome
        /// Scans still waiting to upload; `nil` when the local log couldn't be counted.
        let pendingCount: Int?
        let reportedAt: Date
    }

    /// `nil` until the first run reports.
    private(set) var status: Status?

    private let reports: () async -> AsyncStream<SyncReport>
    private let scanLog: any ScanLogRepository
    private let onUnauthorized: () async -> Void
    private let now: () -> Date

    init(
        reports: @escaping () async -> AsyncStream<SyncReport>,
        scanLog: any ScanLogRepository,
        onUnauthorized: @escaping () async -> Void,
        now: @escaping () -> Date = Date.init
    ) {
        self.reports = reports
        self.scanLog = scanLog
        self.onUnauthorized = onUnauthorized
        self.now = now
    }

    /// Runs for as long as the gate is on screen; returns when the stream ends or the task is cancelled.
    func run() async {
        for await report in await reports() {
            if report.outcome == .failed(.unauthorized) {
                await onUnauthorized()
                return
            }
            let pendingCount = try? await scanLog.pendingCount()
            status = Status(outcome: report.outcome, pendingCount: pendingCount, reportedAt: now())
        }
    }
}
