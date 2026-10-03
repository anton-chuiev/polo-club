import Foundation
import PoloDesign
import PoloDomain

/// What the result screen shows for a gate decision — the domain → copy/component mapping in one place.
struct ScanResultContent: Equatable {
    let status: StatusChip.Status
    let title: String
    let headline: String
    let detail: String?
    /// True when a decision was made but couldn't be written to the scan log.
    let showsLogWarning: Bool

    /// `nil` while scanning or verifying — there's no result to show.
    init?(_ state: GateViewModel.State) {
        switch state {
        case .scanning, .verifying:
            return nil
        case .decided(.allow(let pass), let isLogged):
            status = .allowed
            title = "Allowed"
            headline = "\(pass.kind.label) · \(pass.shortId)"
            detail = "Valid until \(pass.validUntil.formatted(date: .abbreviated, time: .omitted))"
            showsLogWarning = !isLogged
        case .decided(.deny(let reason), let isLogged):
            status = .denied
            title = "Denied"
            headline = reason.title
            detail = reason.message
            showsLogWarning = !isLogged
        case .revocationListUnavailable:
            status = .denied
            title = "Can't verify"
            headline = "Revocation list unavailable"
            detail = "The device couldn't read its local revocation list. Don't admit — scan again."
            // No decision, so nothing was meant to be logged.
            showsLogWarning = false
        }
    }
}

extension Pass {
    /// First block of the pass id — enough for a guard to read out or note down.
    var shortId: String {
        String(id.uuidString.prefix(8))
    }
}

private extension PassKind {
    var label: String {
        switch self {
        case .member: "Member pass"
        case .guest: "Guest pass"
        }
    }
}

private extension DenyReason {
    var title: String {
        switch self {
        case .malformed: "Not a club pass"
        case .unsupportedVersion: "Unsupported pass"
        case .invalidIssuerSignature: "Forged pass"
        case .invalidDeviceSignature: "Wrong device"
        case .staleCode: "Old code"
        case .notYetValid: "Not yet valid"
        case .expired: "Pass expired"
        case .revoked: "Pass revoked"
        }
    }

    var message: String {
        switch self {
        case .malformed: "This code isn't a PoloClub pass, or it's damaged."
        case .unsupportedVersion: "The pass comes from a newer app version. Ask the holder to update the app."
        case .invalidIssuerSignature: "The pass wasn't issued by the club."
        case .invalidDeviceSignature: "The code was copied from another phone. Ask for the pass on the holder's own device."
        case .staleCode: "The code has already rotated — likely a screenshot. Ask for the live pass."
        case .notYetValid: "The pass isn't valid yet."
        case .expired: "The pass is no longer valid."
        case .revoked: "The club has cancelled this pass."
        }
    }
}
