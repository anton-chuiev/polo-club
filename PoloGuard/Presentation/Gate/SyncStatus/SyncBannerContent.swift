import Foundation
import PoloData
import PoloDesign

/// What the gate's sync banner says for the last sync run. Offline is a normal state at a gate,
/// so it reads as information ("scanning works"), not as an error.
struct SyncBannerContent: Equatable {
    let chip: StatusChip.Status
    let chipTitle: String
    let message: String

    init(_ status: SyncStatusViewModel.Status) {
        let waiting = status.pendingCount.map(Self.scansWaiting)
        switch status.outcome {
        case .completed where status.pendingCount == 0:
            chip = .allowed
            chipTitle = "Synced"
            message = "All scans uploaded · \(status.reportedAt.formatted(date: .omitted, time: .shortened))"
        case .completed:
            chip = .pending
            chipTitle = "Syncing"
            message = waiting ?? "Scans are uploading."
        case .offline:
            chip = .offline
            chipTitle = status.pendingCount.map { "Offline · \($0) pending" } ?? "Offline"
            message = "Scanning works offline. Scans upload when the connection is back."
        case .failed, .storageFailed:
            chip = .pending
            chipTitle = "Sync failed"
            message = [waiting, "Retrying automatically."].compactMap { $0 }.joined(separator: " ")
        }
    }

    private static func scansWaiting(_ count: Int) -> String {
        count == 1 ? "1 scan waiting to upload." : "\(count) scans waiting to upload."
    }
}
