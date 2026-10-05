import Foundation
import PoloDomain

package struct RevocationListDTO: Codable, Sendable {
    package let passIds: [UUID]
    package let cursor: Int

    package init(passIds: [UUID], cursor: Int) {
        self.passIds = passIds
        self.cursor = cursor
    }

    func toDomain() -> RevocationList {
        RevocationList(passIds: Set(passIds), cursor: cursor)
    }
}

/// The decision is flattened to `decision` + optional `denyReason` to keep the wire shape plain.
package struct ScanEventDTO: Codable, Sendable {
    package let id: UUID
    package let passId: UUID?
    package let gateId: String
    package let scannedAt: Date
    package let decision: String
    package let denyReason: String?

    package init(_ event: ScanEvent) {
        id = event.id
        passId = event.passId
        gateId = event.gateId
        scannedAt = event.scannedAt
        switch event.decision {
        case .allowed:
            decision = "allowed"
            denyReason = nil
        case .denied(let reason):
            decision = "denied"
            denyReason = reason.rawValue
        }
    }

    package func toDomain() throws -> ScanEvent {
        let scanDecision: ScanDecision
        switch decision {
        case "allowed":
            scanDecision = .allowed
        case "denied":
            guard let denyReason, let reason = DenyReason(rawValue: denyReason) else {
                throw DTOMappingError(field: "denyReason")
            }
            scanDecision = .denied(reason)
        default:
            throw DTOMappingError(field: "decision")
        }
        return ScanEvent(id: id, passId: passId, gateId: gateId, scannedAt: scannedAt, decision: scanDecision)
    }
}

package struct ScanUploadRequestDTO: Codable, Sendable {
    package let events: [ScanEventDTO]
}

package struct ScanUploadResultDTO: Codable, Sendable {
    package let accepted: [UUID]
    package let duplicates: [UUID]

    package init(accepted: [UUID], duplicates: [UUID]) {
        self.accepted = accepted
        self.duplicates = duplicates
    }

    func toDomain() -> ScanUploadResult {
        ScanUploadResult(accepted: Set(accepted), duplicates: Set(duplicates))
    }
}
