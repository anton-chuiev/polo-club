import Foundation
import PoloDesign
import PoloDomain

/// One scan log row: the verdict, when it happened, which pass, and whether the server has it yet.
struct ScanLogRowContent: Equatable {
    let chip: StatusChip.Status
    let title: String
    let detail: String
    let isSynced: Bool

    init(_ entry: ScanLogEntry) {
        let event = entry.event
        switch event.decision {
        case .allowed:
            chip = .allowed
            title = "Allowed"
        case .denied(let reason):
            chip = .denied
            title = reason.title
        }
        let pass = event.passId.map { "Pass \($0.uuidString.prefix(8))" } ?? "Unknown pass"
        detail = "\(event.scannedAt.formatted(date: .omitted, time: .shortened)) · \(event.gateId) · \(pass)"
        if case .synced = entry.syncState {
            isSynced = true
        } else {
            isSynced = false
        }
    }
}
