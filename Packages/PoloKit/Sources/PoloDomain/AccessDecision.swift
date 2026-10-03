import Foundation

/// Outcome of checking a presented pass at the gate.
public enum AccessDecision: Hashable, Sendable {
    case allow(Pass)
    case deny(DenyReason)
}

/// Why a pass was rejected. Cases are listed in the order the verifier checks them.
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
}
