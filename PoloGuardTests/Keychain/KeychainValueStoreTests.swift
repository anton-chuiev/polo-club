import Foundation
import PoloData
import Testing

/// Lives in the app test target: the Keychain needs an entitlement only a host app provides (SPM tests get -34018).
/// Each test uses its own account so they can run in parallel.
struct KeychainValueStoreTests {
    let store = KeychainValueStore<GuardSession>(service: "com.poloclub.tests", account: UUID().uuidString)
    let session = GuardSession(tokens: AuthTokens(accessToken: "access-1", refreshToken: "refresh-1"), gateId: "main-gate")

    @Test("Nothing stored loads as nil")
    func emptyLoadsNil() throws {
        #expect(try store.load() == nil)
    }

    @Test("A saved value loads back unchanged")
    func roundTrip() throws {
        defer { try? store.delete() }

        try store.save(session)

        #expect(try store.load() == session)
    }

    @Test("Saving again replaces the stored value")
    func saveReplaces() throws {
        defer { try? store.delete() }
        let rotated = GuardSession(tokens: AuthTokens(accessToken: "access-2", refreshToken: "refresh-2"), gateId: "main-gate")

        try store.save(session)
        try store.save(rotated)

        #expect(try store.load() == rotated)
    }

    @Test("Deleting removes the value, and deleting again is harmless")
    func deleteIsIdempotent() throws {
        try store.save(session)

        try store.delete()
        try store.delete()

        #expect(try store.load() == nil)
    }
}
