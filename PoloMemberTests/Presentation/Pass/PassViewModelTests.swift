import Foundation
import PoloData
import PoloDomain
import PoloSecurity
import Testing
@testable import PoloMember

@MainActor
struct PassViewModelTests {
    /// 1_800_000_000 is a window boundary; +15 s is mid-window.
    static let now = Date(timeIntervalSince1970: 1_800_000_015)

    static func memberPass(
        id: UUID = UUID(),
        validFrom: Date = now.addingTimeInterval(-86_400),
        validUntil: Date = now.addingTimeInterval(86_400),
        credentialBytes: UInt8 = 1
    ) -> MemberPass {
        MemberPass(
            pass: Pass(id: id, memberId: UUID(), kind: .member, validFrom: validFrom, validUntil: validUntil),
            member: Member(id: UUID(), fullName: "Thandi Mokoena", tier: .full),
            credential: SignedCredential(payload: Data([credentialBytes]), signature: Data([0]))
        )
    }

    // MARK: - Loading

    @Test("A cached pass shows immediately, before any refresh")
    func showsCachedPass() {
        let cached = Self.memberPass()

        let viewModel = makeViewModel(cached: cached)

        #expect(viewModel.phase == .ready(cached))
    }

    @Test("Without a cache the pass loads, then shows")
    func loadsWithoutCache() async {
        let fresh = Self.memberPass()
        let gate = AsyncGate()
        let viewModel = makeViewModel(refresh: { () throws(PassError) in
            await gate.wait()
            return fresh
        })
        #expect(viewModel.phase == .loading)

        let refresh = Task { await viewModel.refresh() }
        await gate.open()
        await refresh.value

        #expect(viewModel.phase == .ready(fresh))
    }

    @Test("A refresh replaces the cached pass with the club's current one")
    func refreshReplacesCache() async {
        let fresh = Self.memberPass(credentialBytes: 2)
        let viewModel = makeViewModel(cached: Self.memberPass(), refresh: { () throws(PassError) in fresh })

        await viewModel.refresh()

        #expect(viewModel.phase == .ready(fresh))
    }

    @Test("No active pass on the club replaces the cached one")
    func revokedPass() async {
        let viewModel = makeViewModel(cached: Self.memberPass(), refresh: { () throws(PassError) in nil })

        await viewModel.refresh()

        #expect(viewModel.phase == .noActivePass)
    }

    @Test("Offline, the cached pass stays and the offline notice shows")
    func offlineKeepsCache() async {
        let cached = Self.memberPass()
        let viewModel = makeViewModel(cached: cached, refresh: { () throws(PassError) in throw .api(.offline) })

        await viewModel.refresh()

        #expect(viewModel.phase == .ready(cached))
        #expect(viewModel.isOffline)
    }

    @Test("A server error keeps the cached pass without the offline notice")
    func serverErrorKeepsCache() async {
        let cached = Self.memberPass()
        let viewModel = makeViewModel(cached: cached, refresh: { () throws(PassError) in throw .api(.server(status: 500, code: nil)) })

        await viewModel.refresh()

        #expect(viewModel.phase == .ready(cached))
        #expect(!viewModel.isOffline)
    }

    @Test("A successful refresh clears the offline notice")
    func onlineClearsOfflineNotice() async {
        var result: Result<MemberPass?, PassError> = .failure(.api(.offline))
        let viewModel = makeViewModel(cached: Self.memberPass(), refresh: { () throws(PassError) in try result.get() })
        await viewModel.refresh()

        result = .success(Self.memberPass())
        await viewModel.refresh()

        #expect(!viewModel.isOffline)
    }

    @Test(
        "Without a cache a failed refresh shows why",
        arguments: [
            (PassError.api(.offline), PassLoadError.offline),
            (.api(.server(status: 500, code: nil)), .unavailable),
            (.invalidCredential, .unavailable),
            (.deviceKeyUnavailable, .unavailable),
        ]
    )
    func failureWithoutCache(error: PassError, expected: PassLoadError) async {
        let viewModel = makeViewModel(refresh: { () throws(PassError) in throw error })

        await viewModel.refresh()

        #expect(viewModel.phase == .failed(expected))
    }

    @Test("Trying again after a failure shows loading, then the pass")
    func retryAfterFailure() async {
        let fresh = Self.memberPass()
        let gate = AsyncGate()
        var attempts = 0
        let viewModel = makeViewModel(refresh: { () throws(PassError) in
            attempts += 1
            if attempts == 1 { throw .api(.offline) }
            await gate.wait()
            return fresh
        })
        await viewModel.refresh()

        let retry = Task { await viewModel.refresh() }
        while !viewModel.isRefreshing {
            await Task.yield()
        }
        #expect(viewModel.phase == .loading)
        await gate.open()
        await retry.value

        #expect(viewModel.phase == .ready(fresh))
    }

    @Test("A cancelled refresh changes nothing")
    func cancelledRefresh() async {
        let viewModel = makeViewModel(refresh: { () throws(PassError) in throw .api(.cancelled) })

        await viewModel.refresh()

        #expect(viewModel.phase == .loading)
    }

    @Test("A rejected session signs the member out")
    func unauthorizedSignsOut() async {
        var signedOut = 0
        let viewModel = makeViewModel(
            cached: Self.memberPass(),
            refresh: { () throws(PassError) in throw .api(.unauthorized) },
            onUnauthorized: { signedOut += 1 }
        )

        await viewModel.refresh()

        #expect(signedOut == 1)
    }

    @Test("A second refresh while one is running is ignored")
    func ignoresConcurrentRefresh() async {
        let gate = AsyncGate()
        var calls = 0
        let viewModel = makeViewModel(refresh: { () throws(PassError) in
            calls += 1
            await gate.wait()
            return Self.memberPass()
        })

        let first = Task { await viewModel.refresh() }
        while !viewModel.isRefreshing {
            await Task.yield()
        }
        await viewModel.refresh()
        await gate.open()
        await first.value

        #expect(calls == 1)
    }

    // MARK: - Status and code

    @Test("Status follows the pass validity dates")
    func statusFromDates() {
        let viewModel = makeViewModel(cached: Self.memberPass(validFrom: Self.now, validUntil: Self.now.addingTimeInterval(60)))

        #expect(viewModel.status(at: Self.now.addingTimeInterval(-1)) == .notYetValid)
        #expect(viewModel.status(at: Self.now) == .active)
        #expect(viewModel.status(at: Self.now.addingTimeInterval(60)) == .expired)
    }

    @Test("The code stays the same within a window and changes at the next one")
    func codeRotatesPerWindow() {
        var signed: [Date] = []
        let viewModel = makeViewModel(cached: Self.memberPass(), makeCode: { _, date in
            signed.append(date)
            return "code-\(Int(date.timeIntervalSince1970) / 30)"
        })

        let first = viewModel.qrPayload(at: Self.now)
        let sameWindow = viewModel.qrPayload(at: Self.now.addingTimeInterval(14))
        let nextWindow = viewModel.qrPayload(at: Self.now.addingTimeInterval(15))

        #expect(first == sameWindow)
        #expect(nextWindow != first)
        #expect(signed.count == 2)
    }

    @Test("A new credential gets a new code within the same window")
    func newCredentialNewCode() async {
        var signedCredentials: [SignedCredential] = []
        let fresh = Self.memberPass(credentialBytes: 2)
        let viewModel = makeViewModel(
            cached: Self.memberPass(),
            refresh: { () throws(PassError) in fresh },
            makeCode: { credential, _ in
                signedCredentials.append(credential)
                return "code"
            }
        )
        _ = viewModel.qrPayload(at: Self.now)

        await viewModel.refresh()
        _ = viewModel.qrPayload(at: Self.now)

        #expect(signedCredentials.last == fresh.credential)
        #expect(signedCredentials.count == 2)
    }

    @Test("An expired pass has no code to show")
    func noCodeWhenExpired() {
        let viewModel = makeViewModel(cached: Self.memberPass(validUntil: Self.now))

        #expect(viewModel.qrPayload(at: Self.now) == nil)
    }

    @Test("The countdown runs to the next rotation")
    func countdown() {
        let viewModel = makeViewModel(cached: Self.memberPass())

        #expect(viewModel.secondsRemaining(at: Self.now) == 15)
    }

    // MARK: - Wallet

    @Test("Adding to Wallet marks the pass as added")
    func addsToWallet() async {
        let wallet = FakeWalletService()
        let cached = Self.memberPass()
        let viewModel = makeViewModel(cached: cached, wallet: wallet)
        #expect(viewModel.canAddToWallet)

        await viewModel.addToWallet()

        #expect(wallet.added == [cached.pass.id])
        #expect(viewModel.isInWallet)
        #expect(!viewModel.canAddToWallet)
    }

    @Test("A pass added earlier shows as added")
    func remembersAddedPass() {
        let cached = Self.memberPass()

        let viewModel = makeViewModel(cached: cached, wallet: FakeWalletService(added: [cached.pass.id]))

        #expect(viewModel.isInWallet)
    }

    @Test("A renewed pass can be added again")
    func renewedPassNotInWallet() async {
        let cached = Self.memberPass()
        let viewModel = makeViewModel(
            cached: cached,
            refresh: { () throws(PassError) in Self.memberPass() },
            wallet: FakeWalletService(added: [cached.pass.id])
        )

        await viewModel.refresh()

        #expect(!viewModel.isInWallet)
        #expect(viewModel.canAddToWallet)
    }

    @Test("Without Wallet on the device there is no button")
    func walletUnavailable() {
        let wallet = FakeWalletService()
        wallet.isAvailable = false

        let viewModel = makeViewModel(cached: Self.memberPass(), wallet: wallet)

        #expect(!viewModel.canAddToWallet)
    }

    // MARK: - Helpers

    private func makeViewModel(
        cached: MemberPass? = nil,
        refresh: @escaping PassViewModel.Refresh = { () throws(PassError) in nil },
        makeCode: @escaping PassViewModel.MakeCode = { _, date in "code-\(date.timeIntervalSince1970)" },
        wallet: FakeWalletService = FakeWalletService(),
        onUnauthorized: @escaping () async -> Void = {}
    ) -> PassViewModel {
        PassViewModel(cached: cached, refresh: refresh, makeCode: makeCode, wallet: wallet, onUnauthorized: onUnauthorized)
    }
}
