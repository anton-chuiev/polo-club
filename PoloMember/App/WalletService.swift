import Foundation
import PassKit
import PoloData
import PoloDomain

/// Apple Wallet behind a seam. A real implementation would download a `.pkpass` for the member's pass and present
/// `PKAddPassesViewController`; signing a `.pkpass` needs a Pass Type ID certificate from a paid developer account,
/// so the demo uses `MockWalletService`.
protocol WalletService {
    /// `false` where Wallet isn't available (e.g. some iPads) — the button is hidden.
    var isAvailable: Bool { get }
    func contains(passId: UUID) -> Bool
    func add(_ pass: MemberPass) async
    /// Sign-out: the next member on this device starts with an empty Wallet state.
    func removeAll()
}

/// DEMO: pretends every add succeeds and remembers which passes were "added".
/// Only pass ids are stored — no personal data — so `UserDefaults` is enough.
struct MockWalletService: WalletService {
    private static let key = "wallet.addedPassIds"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var isAvailable: Bool {
        PKPassLibrary.isPassLibraryAvailable()
    }

    func contains(passId: UUID) -> Bool {
        addedPassIds.contains(passId.uuidString)
    }

    func add(_ pass: MemberPass) async {
        defaults.set(Array(addedPassIds.union([pass.pass.id.uuidString])), forKey: Self.key)
    }

    func removeAll() {
        defaults.removeObject(forKey: Self.key)
    }

    private var addedPassIds: Set<String> {
        Set(defaults.stringArray(forKey: Self.key) ?? [])
    }
}
