import Foundation
import PoloDomain

/// The member's POPIA consent on the server. Caching the latest record for an offline launch is the app's job.
public struct ConsentRepository: Sendable {
    private let api: any APIClient

    public init(api: any APIClient) {
        self.api = api
    }

    public func policy() async throws(APIError) -> ConsentPolicy {
        try await api.send(PoloAPI.consentPolicy)
    }

    /// `nil` when the member hasn't agreed to anything yet — the server answers that with a 404.
    public func record() async throws(APIError) -> ConsentRecord? {
        do {
            return try await api.send(PoloAPI.myConsent)
        } catch .notFound {
            return nil
        }
    }

    /// Fails with `.conflict` when `version` is no longer the current policy.
    public func accept(_ purposes: Set<ConsentPurpose>, version: Int) async throws(APIError) -> ConsentRecord {
        try await api.send(PoloAPI.acceptConsent(purposes, version: version))
    }
}
