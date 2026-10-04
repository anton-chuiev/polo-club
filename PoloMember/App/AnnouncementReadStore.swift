import Foundation

/// Which announcements the member has opened on this device. Only club announcement ids — no personal data —
/// so `UserDefaults` is enough, as for the calendar's "added" flags.
struct AnnouncementReadStore {
    private static let key = "updates.readAnnouncementIds"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func readIds() -> Set<UUID> {
        Set((defaults.stringArray(forKey: Self.key) ?? []).compactMap(UUID.init(uuidString:)))
    }

    func markRead(_ id: UUID) {
        let ids = readIds().union([id]).map(\.uuidString)
        defaults.set(ids, forKey: Self.key)
    }

    /// Sign-out: the next member on this device starts with everything unread.
    func removeAll() {
        defaults.removeObject(forKey: Self.key)
    }
}
