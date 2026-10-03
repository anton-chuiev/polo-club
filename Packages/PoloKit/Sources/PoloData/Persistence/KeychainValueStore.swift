import Foundation
import Security

/// A single secret value kept across launches — the seam app code depends on, so tests can swap the Keychain out.
public protocol SecureValueStore<Value>: Sendable {
    associatedtype Value: Codable & Sendable

    /// `nil` when nothing is stored.
    func load() throws(KeychainError) -> Value?
    /// Replaces whatever was stored.
    func save(_ value: Value) throws(KeychainError)
    /// Removing a value that isn't there is not an error.
    func delete() throws(KeychainError)
}

public enum KeychainError: Error, Equatable, Sendable {
    case unexpectedStatus(OSStatus)
    /// The stored bytes no longer decode as `Value` — e.g. written by an older build.
    case corruptedValue
    case encodingFailed
}

/// One generic-password Keychain item holding a JSON-encoded value.
/// Readable after the first unlock (a gate device must keep working when locked) and never migrated to another device.
public struct KeychainValueStore<Value: Codable & Sendable>: SecureValueStore {
    private let service: String
    private let account: String

    public init(service: String, account: String) {
        self.service = service
        self.account = account
    }

    public func load() throws(KeychainError) -> Value? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data, let value = try? JSONDecoder().decode(Value.self, from: data) else {
                throw .corruptedValue
            }
            return value
        case errSecItemNotFound:
            return nil
        default:
            throw .unexpectedStatus(status)
        }
    }

    public func save(_ value: Value) throws(KeychainError) {
        guard let data = try? JSONEncoder().encode(value) else { throw .encodingFailed }

        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        switch status {
        case errSecSuccess:
            return
        case errSecItemNotFound:
            let addStatus = SecItemAdd(baseQuery.merging(attributes) { $1 } as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw .unexpectedStatus(addStatus) }
        default:
            throw .unexpectedStatus(status)
        }
    }

    public func delete() throws(KeychainError) {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw .unexpectedStatus(status) }
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}
