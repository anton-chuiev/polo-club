import Foundation

/// A place in the app that a `poloclub://` URL or a push notification can open.
/// Anything it doesn't recognise is ignored rather than guessed at.
nonisolated enum DeepLink: Equatable, Sendable {
    case pass
    case schedule
    case updates
    case announcement(UUID)

    static let scheme = "poloclub"
    /// The custom key in a push payload that carries a `poloclub://` URL.
    static let payloadKey = "deepLink"

    /// `poloclub://pass`, `poloclub://schedule`, `poloclub://updates`, `poloclub://updates/<announcement id>`.
    init?(url: URL) {
        guard url.scheme?.lowercased() == Self.scheme, let host = url.host()?.lowercased() else { return nil }
        let path = url.pathComponents.filter { $0 != "/" }
        switch (host, path.count) {
        case ("pass", 0): self = .pass
        case ("schedule", 0): self = .schedule
        case ("updates", 0): self = .updates
        case ("updates", 1):
            guard let id = UUID(uuidString: path[0]) else { return nil }
            self = .announcement(id)
        default:
            return nil
        }
    }

    init?(notification userInfo: [AnyHashable: Any]) {
        guard let link = userInfo[Self.payloadKey] as? String, let url = URL(string: link) else { return nil }
        self.init(url: url)
    }
}
