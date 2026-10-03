import Foundation
import PoloDomain

public struct SwiftDataRevocationRepository: RevocationRepository {
    let store: LocalStore

    public func revokedPassIds() async throws -> Set<UUID> {
        try await store.revokedPassIds()
    }
}
