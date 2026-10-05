#if DEBUG
import Foundation
import Security

/// DEBUG-only: the `-uiTesting` launch argument UI tests pass so every run starts from a clean install —
/// signed out, empty caches, no simulated latency.
public enum UITestLaunch {
    public static let argument = "-uiTesting"

    public static var isActive: Bool {
        ProcessInfo.processInfo.arguments.contains(argument)
    }

    /// Erases what this app keeps between launches: its Keychain items, Application Support (SwiftData store and JSON
    /// caches), temporary files and `UserDefaults`. Call before anything opens a store.
    public static func eraseAppData() {
        // Every value the apps keep in the Keychain, the device key included, is a generic password.
        SecItemDelete([kSecClass as String: kSecClassGenericPassword] as CFDictionary)
        let fileManager = FileManager.default
        for directory in [URL.applicationSupportDirectory, URL.temporaryDirectory] {
            let contents = (try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
            for url in contents {
                try? fileManager.removeItem(at: url)
            }
        }
        if let domain = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: domain)
        }
    }
}
#endif
