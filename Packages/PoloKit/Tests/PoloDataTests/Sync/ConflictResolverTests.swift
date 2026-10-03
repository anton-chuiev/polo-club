import Foundation
@testable import PoloData
import PoloDomain
import Testing

struct ConflictResolverTests {
    let known = UUID()
    let new = UUID()

    @Test("A revocation delta is merged into the local set with the server cursor")
    func mergesDelta() {
        let resolution = ConflictResolver.resolve(
            delta: RevocationList(passIds: [new], cursor: 4),
            local: [known],
            localCursor: 3
        )

        #expect(resolution == .store(passIds: [known, new], cursor: 4))
    }

    @Test("An empty delta keeps the local set and cursor")
    func emptyDeltaKeepsState() {
        let resolution = ConflictResolver.resolve(
            delta: RevocationList(passIds: [], cursor: 3),
            local: [known],
            localCursor: 3
        )

        #expect(resolution == .store(passIds: [known], cursor: 3))
    }

    @Test("A server cursor behind the local one asks for a full refetch")
    func cursorRegressionRefetches() {
        let resolution = ConflictResolver.resolve(
            delta: RevocationList(passIds: [new], cursor: 1),
            local: [known],
            localCursor: 3
        )

        #expect(resolution == .refetchFromStart)
    }

    @Test("Accepted and duplicate scan events both count as synced")
    func duplicatesCountAsSynced() {
        let result = ScanUploadResult(accepted: [known], duplicates: [new])

        #expect(ConflictResolver.syncedEventIds(result) == [known, new])
    }
}
