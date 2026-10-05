import Foundation
import PoloDesign
import PoloDomain

/// What the result screen shows for a gate decision — the domain → copy/component mapping in one place.
struct ScanResultContent: Equatable {
    let status: StatusChip.Status
    let title: String
    let headline: String
    let detail: String?
    /// An allowed guest pass: the guard should see the sponsor come in with them.
    let isGuest: Bool
    /// True when a decision was made but couldn't be written to the scan log.
    let showsLogWarning: Bool

    /// `nil` while scanning or verifying — there's no result to show.
    init?(_ state: GateViewModel.State) {
        switch state {
        case .scanning, .verifying:
            return nil
        case .decided(let verdict, let isLogged):
            showsLogWarning = !isLogged
            switch verdict.decision {
            case .allow(let pass):
                status = .allowed
                title = "Allowed"
                headline = "\(pass.kind.label) · \(pass.shortId)"
                switch pass.kind {
                case .member:
                    isGuest = false
                    detail = "Valid until \(pass.validUntil.formatted(date: .abbreviated, time: .omitted))"
                case .guest:
                    isGuest = true
                    detail = "Visit date \(pass.validFrom.formatted(Self.clubDay)) · arrives with their sponsor"
                }
            case .deny(let reason, _):
                isGuest = false
                status = .denied
                title = "Denied"
                headline = reason.title
                detail = verdict.earlierEntry.map { "\(reason.message) \(Self.enteredLine($0))" } ?? reason.message
            }
        case .cannotVerify:
            status = .denied
            title = "Can't verify"
            headline = "Pass data unavailable"
            detail = "The device couldn't read its revocation list or scan log. Don't admit — scan again."
            isGuest = false
            // No decision, so nothing was meant to be logged.
            showsLogWarning = false
        }
    }

    /// A guest pass covers one club day; shown in club time so it never reads as the day before.
    private static let clubDay: Date.FormatStyle = {
        var style = Date.FormatStyle(date: .complete, time: .omitted)
        style.timeZone = ClubEvent.clubTimeZone
        return style
    }()

    /// When and where the pass was already let in — what the guard needs to question the holder.
    static func enteredLine(_ entry: ScanEvent) -> String {
        "Entered at \(entry.scannedAt.formatted(date: .omitted, time: .shortened)) · \(entry.gateId)."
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

extension DenyReason {
    /// Short name of the reason — also the scan log's row title.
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
        case .alreadyEntered: "Already entered"
        }
    }

    fileprivate var message: String {
        switch self {
        case .malformed: "This code isn't a PoloClub pass, or it's damaged."
        case .unsupportedVersion: "The pass comes from a newer app version. Ask the holder to update the app."
        case .invalidIssuerSignature: "The pass wasn't issued by the club."
        case .invalidDeviceSignature: "The code was copied from another phone. Ask for the pass on the holder's own device."
        case .staleCode: "The code has already rotated — likely a screenshot. Ask for the live pass."
        case .notYetValid: "The pass isn't valid yet."
        case .expired: "The pass is no longer valid."
        case .revoked: "The club has cancelled this pass."
        case .alreadyEntered: "This pass was let in moments ago — it may have been handed back over the fence."
        }
    }
}
