import Foundation
import PoloData

/// A `SecureValueStore` in memory — unhosted package tests can't reach the Keychain.
final class InMemoryValueStore<Value: Codable & Sendable>: SecureValueStore, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value?
    private let failure: KeychainError?

    init(_ value: Value? = nil, failingWith failure: KeychainError? = nil) {
        stored = value
        self.failure = failure
    }

    var value: Value? {
        lock.withLock { stored }
    }

    func load() throws(KeychainError) -> Value? {
        lock.lock()
        defer { lock.unlock() }
        if let failure { throw failure }
        return stored
    }

    func save(_ value: Value) throws(KeychainError) {
        lock.lock()
        defer { lock.unlock() }
        if let failure { throw failure }
        stored = value
    }

    func delete() throws(KeychainError) {
        lock.withLock { stored = nil }
    }
}
