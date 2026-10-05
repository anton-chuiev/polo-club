import CryptoKit
import Foundation
import PoloDomain
import PoloSecurity

/// A sponsored guest and the credential the sponsor's phone presents for them at the gate.
public struct GuestPass: Identifiable, Hashable, Sendable {
    public let sponsorship: Sponsorship
    public let credential: SignedCredential

    public init(sponsorship: Sponsorship, credential: SignedCredential) {
        self.sponsorship = sponsorship
        self.credential = credential
    }

    public var id: UUID { sponsorship.id }
}

/// The club's sponsorship rules and the member's guests, soonest visit first.
public struct GuestList: Hashable, Sendable {
    public let policy: SponsorshipPolicy
    public let guests: [GuestPass]

    public init(policy: SponsorshipPolicy, guests: [GuestPass]) {
        self.policy = policy
        self.guests = guests.sorted { $0.sponsorship.visitDate < $1.sponsorship.visitDate }
    }

    public var sponsorships: [Sponsorship] {
        guests.map(\.sponsorship)
    }
}

public enum SponsorshipError: Error, Equatable, Sendable {
    case api(APIError)
    /// The month of the visit has no guest passes left.
    case limitReached
    case invalidVisitDate
    case invalidGuestName
    /// The visit day has started; the guest may already be on the grounds.
    case tooLateToCancel
    /// The Keychain couldn't read or store this device's signing key.
    case deviceKeyUnavailable
    /// A credential failed the issuer check or isn't a guest pass.
    case invalidCredential
}

/// The guests the member sponsored, with credentials bound to this device's key. Cached in the Keychain — guest names
/// are personal data — so a guest's QR shows at the gate without signal.
public struct SponsorshipRepository: Sendable {
    /// One Keychain item: the wire entries as received, verified again whenever they're read.
    public struct CacheEntry: Codable, Sendable {
        let policy: SponsorshipPolicy
        let sponsorships: [SponsorshipDTO]
    }

    private let api: any APIClient
    private let deviceKey: DeviceKey
    private let cache: any SecureValueStore<CacheEntry>
    private let fence: SessionFence
    private let issuerPublicKey: Curve25519.Signing.PublicKey

    public init(
        api: any APIClient,
        deviceKey: DeviceKey,
        cache: any SecureValueStore<CacheEntry>,
        fence: SessionFence,
        issuerPublicKey: Curve25519.Signing.PublicKey = ClubKeys.demoIssuerPublicKey
    ) {
        self.api = api
        self.deviceKey = deviceKey
        self.cache = cache
        self.fence = fence
        self.issuerPublicKey = issuerPublicKey
    }

    /// The last list fetched on this device; `nil` when there is none or it can't be read.
    /// A guest whose credential no longer verifies is left out.
    public func cachedGuests() -> GuestList? {
        guard let entry = try? cache.load() else { return nil }
        return GuestList(policy: entry.policy, guests: entry.sponsorships.compactMap { try? guestPass($0) })
    }

    /// Fetches the guests with credentials for this device and caches them. Any failure leaves the cache as it was.
    public func refresh() async throws(SponsorshipError) -> GuestList {
        let generation = fence.current()
        let key = try signingKey()
        let response: SponsorshipListDTO
        do {
            response = try await api.send(PoloAPI.sponsorships(devicePublicKey: key.publicKey))
        } catch {
            throw .api(error)
        }
        let list = GuestList(policy: response.policy, guests: try response.sponsorships.map(guestPass))
        save(CacheEntry(policy: response.policy, sponsorships: response.sponsorships), ifStill: generation)
        return list
    }

    /// Issues a guest pass for `visitDate`'s club day and adds it to the cached list.
    public func sponsor(guestName: String, visitDate: Date) async throws(SponsorshipError) -> GuestList {
        let generation = fence.current()
        let key = try signingKey()
        let created: SponsorshipDTO
        do {
            created = try await api.send(PoloAPI.sponsor(guestName: guestName, visitDate: visitDate, devicePublicKey: key.publicKey))
        } catch .conflict {
            throw .limitReached
        } catch .server(422, "invalid_visit_date"?) {
            throw .invalidVisitDate
        } catch .server(422, "invalid_guest_name"?) {
            throw .invalidGuestName
        } catch {
            throw .api(error)
        }
        _ = try guestPass(created)
        return try await updateCache(ifStill: generation) { $0.filter { $0.id != created.id } + [created] }
    }

    /// Cancels an upcoming guest pass; the club revokes it, so gates deny it after their next sync.
    public func cancel(_ sponsorshipId: UUID) async throws(SponsorshipError) -> GuestList {
        let generation = fence.current()
        do {
            try await api.send(PoloAPI.cancelSponsorship(id: sponsorshipId))
        } catch .notFound {
            // Already gone on the server (cancelled from another session): drop it here too.
        } catch .conflict {
            throw .tooLateToCancel
        } catch {
            throw .api(error)
        }
        return try await updateCache(ifStill: generation) { $0.filter { $0.id != sponsorshipId } }
    }

    /// Signs guest QR codes with this device's key — the same key as the member's own pass.
    public func presenter() throws(SponsorshipError) -> PassPresenter {
        guard let presenter = deviceKey.presenter() else { throw .deviceKeyUnavailable }
        return presenter
    }

    /// Sign-out (after `SessionFence.endSession()`): the next member on this device doesn't see these guests.
    /// The device key is cleared by `PassRepository`.
    public func clear() {
        try? cache.delete()
    }

    // MARK: - Private

    private func signingKey() throws(SponsorshipError) -> Curve25519.Signing.PrivateKey {
        guard let key = deviceKey.loadOrCreate() else { throw .deviceKeyUnavailable }
        return key
    }

    private func guestPass(_ dto: SponsorshipDTO) throws(SponsorshipError) -> GuestPass {
        let credential = dto.credential.toDomain()
        guard let pass = try? credential.pass(verifiedWith: issuerPublicKey), case .guest = pass.kind else {
            throw .invalidCredential
        }
        return GuestPass(sponsorship: Sponsorship(id: dto.id, guestName: dto.guestName, pass: pass), credential: credential)
    }

    /// Applies a change the server has accepted to the cached list. Without a cached list (its write failed earlier)
    /// the whole list is fetched instead.
    private func updateCache(
        ifStill generation: Int,
        _ change: ([SponsorshipDTO]) -> [SponsorshipDTO]
    ) async throws(SponsorshipError) -> GuestList {
        guard let entry = try? cache.load() else { return try await refresh() }
        let updated = CacheEntry(policy: entry.policy, sponsorships: change(entry.sponsorships))
        save(updated, ifStill: generation)
        return GuestList(policy: updated.policy, guests: updated.sponsorships.compactMap { try? guestPass($0) })
    }

    /// Best effort: without the cache the guests still show now, just not after an offline relaunch.
    /// Never after a sign-out that happened while the request was in flight.
    private func save(_ entry: CacheEntry, ifStill generation: Int) {
        fence.save(ifStill: generation) { try? cache.save(entry) }
    }
}
