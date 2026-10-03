import Foundation

/// Turns a scanned code into a decision without the network. `PoloSecurity.PassVerifier` is the real one;
/// the protocol lets the gate's use case (`GateDecision`) live in the domain layer.
public protocol PassVerifying: Sendable {
    func verify(_ payload: String, at date: Date, revokedPassIds: Set<UUID>) -> AccessDecision
}
