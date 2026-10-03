import Foundation
import PoloDomain

/// The merge rules for data that comes back from the server.
enum ConflictResolver {
    enum RevocationResolution: Equatable {
        case store(passIds: Set<UUID>, cursor: Int)
        /// The server's history no longer matches ours; fetch the whole list and replace the local one.
        case refetchFromStart
    }

    /// Server wins. Revocations only accumulate, so a delta is merged into the local set — unless the
    /// server's cursor went backwards (its state was reset, e.g. the in-memory mock relaunched).
    static func resolve(delta: RevocationList, local: Set<UUID>, localCursor: Int) -> RevocationResolution {
        guard delta.cursor >= localCursor else { return .refetchFromStart }
        return .store(passIds: local.union(delta.passIds), cursor: delta.cursor)
    }

    /// Scan events are append-only and deduped by idempotency key on the server, so a duplicate
    /// (an earlier upload landed but its response was lost) counts as synced too.
    static func syncedEventIds(_ result: ScanUploadResult) -> Set<UUID> {
        result.accepted.union(result.duplicates)
    }
}
