import CryptoKit
import Foundation
import os
import PoloSecurity

/// This device's signing key. The club binds every credential the device holds — the member's pass and the guest
/// passes they sponsored — to it, so all of them share one key.
public final class DeviceKey: Sendable {
    private let store: any SecureValueStore<Data>
    /// Two first refreshes running at once would each create a key, and the credential bound to the overwritten one
    /// could never be shown.
    private let creation = OSAllocatedUnfairLock()

    /// - Parameter store: the raw Curve25519 private key. Must stay on this device — a copied credential is useless
    ///   without it.
    public init(store: any SecureValueStore<Data>) {
        self.store = store
    }

    /// The key to bind a new credential to; created on first use. `nil` when the Keychain fails.
    func loadOrCreate() -> Curve25519.Signing.PrivateKey? {
        creation.withLockUnchecked {
            if let key = existing() { return key }
            let key = Curve25519.Signing.PrivateKey()
            do {
                try store.save(key.rawRepresentation)
                return key
            } catch {
                return nil
            }
        }
    }

    /// Signs QR codes with this device's key. Never creates one: a new key wouldn't match the cached credentials.
    func presenter() -> PassPresenter? {
        existing().map { PassPresenter(deviceKey: $0) }
    }

    /// Sign-out: the next sign-in binds new credentials to a new key.
    func delete() {
        try? store.delete()
    }

    private func existing() -> Curve25519.Signing.PrivateKey? {
        guard let raw = try? store.load() else { return nil }
        return try? Curve25519.Signing.PrivateKey(rawRepresentation: raw)
    }
}
