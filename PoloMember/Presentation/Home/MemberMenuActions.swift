import Foundation

/// Account and demo actions the tabs share; the pass tab adds its own pass-specific demo item.
struct MemberMenuActions {
    let signOut: () async -> Void
    let openPrivacy: () -> Void
    /// DEBUG only: publishes a new consent policy version on the mock server.
    let publishNewPolicy: (() async -> Void)?
    /// DEBUG only: revokes the given pass on the mock server.
    let revokePass: ((UUID) async -> Void)?
}
