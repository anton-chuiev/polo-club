import Foundation
import Testing
@testable import PoloMember

/// A class so `deinit` can remove each test's defaults suite.
@MainActor
final class AnnouncementReadStoreTests {
    let suiteName = "AnnouncementReadStoreTests-\(UUID().uuidString)"
    let defaults: UserDefaults
    let store: AnnouncementReadStore

    init() throws {
        defaults = try #require(UserDefaults(suiteName: suiteName))
        store = AnnouncementReadStore(defaults: defaults)
    }

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
    }

    @Test("Marked ids are remembered, each once")
    func remembersReadIds() {
        let first = UUID()
        let second = UUID()

        store.markRead(first)
        store.markRead(second)
        store.markRead(first)

        #expect(AnnouncementReadStore(defaults: defaults).readIds() == [first, second])
    }

    @Test("Removing all forgets every read id")
    func removeAll() {
        store.markRead(UUID())

        store.removeAll()

        #expect(store.readIds().isEmpty)
    }
}
