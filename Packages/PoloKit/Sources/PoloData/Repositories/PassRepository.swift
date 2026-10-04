import CryptoKit
import Foundation
import PoloDomain
import PoloSecurity

/// What the pass card shows: the pass read from a club-verified credential, and who it belongs to.
public struct MemberPass: Hashable, Sendable {
    public let pass: Pass
    public let member: Member
    public let credential: SignedCredential

    public init(pass: Pass, member: Member, credential: SignedCredential) {
        self.pass = pass
        self.member = member
        self.credential = credential
    }
}

public enum PassError: Error, Equatable, Sendable {
    case api(APIError)
    /// The Keychain couldn't read or store this device's signing key.
    case deviceKeyUnavailable
    /// The server's credential failed the issuer check.
    case invalidCredential
}

/// The member's pass on this device: a device signing key, the credential the club bound to it, and the member.
/// Both are cached so the pass shows — and its QR keeps rotating — offline.
public struct PassRepository: Sendable {
    /// One Keychain item: the credential and the member it was issued to, refreshed together.
    public struct CacheEntry: Codable, Sendable {
        let credential: SignedCredential
        let member: Member
    }

    private let api: any APIClient
    private let deviceKeyStore: any SecureValueStore<Data>
    private let cache: any SecureValueStore<CacheEntry>
    private let issuerPublicKey: Curve25519.Signing.PublicKey
    private let fence: SessionFence

    /// - Parameter deviceKeyStore: the raw Curve25519 private key. Must stay on this device —
    ///   the credential is bound to it, so a copied credential is useless elsewhere.
    public init(
        api: any APIClient,
        deviceKeyStore: any SecureValueStore<Data>,
        cache: any SecureValueStore<CacheEntry>,
        fence: SessionFence,
        issuerPublicKey: Curve25519.Signing.PublicKey = ClubKeys.demoIssuerPublicKey
    ) {
        self.api = api
        self.deviceKeyStore = deviceKeyStore
        self.cache = cache
        self.issuerPublicKey = issuerPublicKey
        self.fence = fence
    }

    /// The last pass fetched on this device; `nil` when there is none or it no longer verifies.
    public func cachedPass() -> MemberPass? {
        guard let entry = try? cache.load() else { return nil }
        return try? memberPass(credential: entry.credential, member: entry.member)
    }

    /// Fetches a fresh credential and member, then caches them. `nil` means the member has no active pass
    /// (e.g. it was revoked) — the cache is cleared so the old QR isn't shown.
    public func refresh() async throws(PassError) -> MemberPass? {
        let generation = fence.current()
        let deviceKey = try loadOrCreateDeviceKey()
        let credential: SignedCredential
        let member: Member
        do {
            credential = try await api.send(PoloAPI.credential(devicePublicKey: deviceKey.publicKey))
        } catch .notFound {
            try? cache.delete()
            return nil
        } catch {
            throw .api(error)
        }
        // Only the credential's 404 means "no active pass"; any failure here keeps the cache.
        do {
            member = try await api.send(PoloAPI.me)
        } catch {
            throw .api(error)
        }
        let memberPass = try memberPass(credential: credential, member: member)
        // Best effort: without the cache the pass still shows now, just not after an offline relaunch.
        // Never after a sign-out that happened while the requests were in flight — the member's data must not outlive it.
        fence.save(ifStill: generation) { try? cache.save(CacheEntry(credential: credential, member: member)) }
        return memberPass
    }

    /// Signs QR codes with this device's key. Never creates one: a new key wouldn't match the cached credential.
    public func presenter() throws(PassError) -> PassPresenter {
        guard let raw = try? deviceKeyStore.load(),
              let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw)
        else { throw .deviceKeyUnavailable }
        return PassPresenter(deviceKey: key)
    }

    /// Sign-out (after `SessionFence.endSession()`): forgets the pass and the device key; the next sign-in binds a new credential to a new key.
    public func clear() {
        try? cache.delete()
        try? deviceKeyStore.delete()
    }

    private func loadOrCreateDeviceKey() throws(PassError) -> Curve25519.Signing.PrivateKey {
        do {
            if let raw = try deviceKeyStore.load(), let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw) {
                return key
            }
            let key = Curve25519.Signing.PrivateKey()
            try deviceKeyStore.save(key.rawRepresentation)
            return key
        } catch {
            throw .deviceKeyUnavailable
        }
    }

    private func memberPass(credential: SignedCredential, member: Member) throws(PassError) -> MemberPass {
        guard let pass = try? credential.pass(verifiedWith: issuerPublicKey) else { throw .invalidCredential }
        return MemberPass(pass: pass, member: member, credential: credential)
    }
}
