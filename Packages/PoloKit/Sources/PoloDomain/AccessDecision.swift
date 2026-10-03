import Foundation

/// Outcome of checking a presented pass at the gate.
public enum AccessDecision: Hashable, Sendable {
    case allow(Pass)
    /// `pass` is set once the pass is known to be genuine (club-issued), so a denial can still be tied to it
    /// in the scan log; it's `nil` when the code is unreadable or forged.
    case deny(DenyReason, pass: Pass?)

    /// The pass the decision is about, when it's known to be genuine.
    public var pass: Pass? {
        switch self {
        case .allow(let pass): pass
        case .deny(_, let pass): pass
        }
    }
}

/// Why a pass was rejected. Cases are listed in the order the gate checks them.
public enum DenyReason: String, Hashable, Codable, Sendable, CaseIterable {
    /// Not a pass code, or a damaged one.
    case malformed
    /// A pass code from a format version this build doesn't understand.
    case unsupportedVersion
    /// The credential wasn't issued by the club (forged or altered).
    case invalidIssuerSignature
    /// The code wasn't produced by the device the credential was issued to.
    case invalidDeviceSignature
    /// The code is outside the rotation window — typically a screenshot.
    case staleCode
    case notYetValid
    case expired
    case revoked
    /// Anti-passback: the pass was already let in at this gate a moment ago, so someone may be re-using it.
    case alreadyEntered
}
