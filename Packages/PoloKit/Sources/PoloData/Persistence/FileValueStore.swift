import Foundation

/// A single cached value that isn't personal data — the Keychain is reserved for secrets and personal data.
public protocol ValueStore<Value>: Sendable {
    associatedtype Value: Codable & Sendable

    /// `nil` when nothing is stored.
    func load() throws -> Value?
    /// Replaces whatever was stored.
    func save(_ value: Value) throws
    /// Removing a value that isn't there is not an error.
    func delete() throws
}

/// One JSON file holding a value, written atomically so a crash mid-write leaves the previous value intact.
public struct FileValueStore<Value: Codable & Sendable>: ValueStore {
    private let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// A file in Application Support — kept across launches, unlike Caches, so the schedule survives an offline relaunch
    /// even when the system is short on space.
    public static func applicationSupport(named name: String) -> FileValueStore {
        FileValueStore(url: URL.applicationSupportDirectory.appending(path: name))
    }

    public func load() throws -> Value? {
        guard FileManager.default.fileExists(atPath: url.path()) else { return nil }
        return try JSONCoding.decoder.decode(Value.self, from: Data(contentsOf: url))
    }

    public func save(_ value: Value) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONCoding.encoder.encode(value).write(to: url, options: .atomic)
    }

    public func delete() throws {
        guard FileManager.default.fileExists(atPath: url.path()) else { return }
        try FileManager.default.removeItem(at: url)
    }
}
