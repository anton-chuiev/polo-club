import Foundation

/// Passes revoked since a given server cursor. Revocations are additive (server wins),
/// so a client merges `passIds` into its local set and stores `cursor` for the next request.
public struct RevocationList: Hashable, Sendable {
    public let passIds: Set<UUID>
    public let cursor: Int

    public init(passIds: Set<UUID>, cursor: Int) {
        self.passIds = passIds
        self.cursor = cursor
    }
}
