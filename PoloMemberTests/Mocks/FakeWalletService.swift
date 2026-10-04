import Foundation
import PoloData
import PoloDomain
@testable import PoloMember

/// Records adds in memory; `isAvailable` is settable to cover devices without Wallet.
final class FakeWalletService: WalletService {
    var isAvailable = true
    private(set) var added: [UUID] = []

    init(added: [UUID] = []) {
        self.added = added
    }

    func contains(passId: UUID) -> Bool {
        added.contains(passId)
    }

    func add(_ pass: MemberPass) async {
        added.append(pass.pass.id)
    }

    func removeAll() {
        added = []
    }
}
