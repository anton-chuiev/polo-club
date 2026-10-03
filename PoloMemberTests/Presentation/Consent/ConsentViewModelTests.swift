import Foundation
import PoloData
import PoloDomain
import Testing
@testable import PoloMember

@MainActor
struct ConsentViewModelTests {
    static let policy = ConsentPolicy(version: 2, items: [
        .init(purpose: .accessControl, title: "Club access", summary: "", isRequired: true),
        .init(purpose: .photo, title: "Photo", summary: "", isRequired: false),
        .init(purpose: .clubUpdates, title: "Updates", summary: "", isRequired: false),
    ])

    static func record(version: Int = 2, _ purposes: Set<ConsentPurpose> = [.accessControl]) -> ConsentRecord {
        ConsentRecord(version: version, grantedPurposes: purposes, recordedAt: Date(timeIntervalSince1970: 0))
    }

    // MARK: - Loading

    @Test("A member without a current consent sees the policy with nothing ticked")
    func showsPolicyWithNothingGranted() async {
        let stale = Self.record(version: 1, [.accessControl, .photo])
        let viewModel = makeViewModel(load: { () throws(APIError) in (Self.policy, stale) })

        await viewModel.loadPolicy()

        #expect(viewModel.phase == .loaded(Self.policy))
        #expect(viewModel.granted.isEmpty)
        #expect(!viewModel.canAccept)
    }

    @Test("A member who already agreed to the current version goes straight on")
    func skipsWhenAlreadySatisfied() async {
        var accepted: [ConsentRecord] = []
        let record = Self.record([.accessControl, .photo])
        let viewModel = makeViewModel(load: { () throws(APIError) in (Self.policy, record) }, onAccepted: { accepted.append($0) })

        await viewModel.loadPolicy()

        #expect(accepted == [record])
        #expect(viewModel.phase == .loading)
    }

    @Test(
        "A failed load shows why",
        arguments: [(APIError.offline, ConsentError.offline), (.server(status: 500, code: nil), .unavailable), (.decoding, .unavailable)]
    )
    func loadFailure(error: APIError, expected: ConsentError) async {
        let viewModel = makeViewModel(load: { () throws(APIError) in throw error })

        await viewModel.loadPolicy()

        #expect(viewModel.phase == .failed(expected))
    }

    @Test("A rejected session on load signs the member out")
    func loadUnauthorizedSignsOut() async {
        var signedOut = 0
        let viewModel = makeViewModel(load: { () throws(APIError) in throw .unauthorized }, onUnauthorized: { signedOut += 1 })

        await viewModel.loadPolicy()

        #expect(signedOut == 1)
    }

    // MARK: - Agreeing

    @Test("Agree needs every required purpose")
    func requiresRequiredPurposes() async {
        let viewModel = await loadedViewModel()

        viewModel.setGranted(.photo, true)
        #expect(!viewModel.canAccept)

        viewModel.setGranted(.accessControl, true)
        #expect(viewModel.canAccept)

        viewModel.setGranted(.accessControl, false)
        #expect(!viewModel.canAccept)
    }

    @Test("Agreeing sends the chosen purposes with the policy version and hands the record on")
    func agreeSendsChoice() async {
        var sent: [(Set<ConsentPurpose>, Int)] = []
        var accepted: [ConsentRecord] = []
        let record = Self.record([.accessControl, .clubUpdates])
        let viewModel = await loadedViewModel(
            accept: { purposes, version throws(APIError) in
                sent.append((purposes, version))
                return record
            },
            onAccepted: { accepted.append($0) }
        )
        viewModel.setGranted(.accessControl, true)
        viewModel.setGranted(.clubUpdates, true)

        await viewModel.agree()

        #expect(sent.map(\.0) == [[.accessControl, .clubUpdates]])
        #expect(sent.map(\.1) == [2])
        #expect(accepted == [record])
        #expect(!viewModel.isSaving)
    }

    @Test("Agree does nothing without the required purposes")
    func agreeWithoutRequiredDoesNothing() async {
        var calls = 0
        let viewModel = await loadedViewModel(accept: { _, _ throws(APIError) in
            calls += 1
            return Self.record()
        })
        viewModel.setGranted(.photo, true)

        await viewModel.agree()

        #expect(calls == 0)
    }

    @Test(
        "A failed agree keeps the policy and shows why",
        arguments: [(APIError.offline, ConsentError.offline), (.server(status: 422, code: "consent_required_missing"), .unavailable)]
    )
    func agreeFailure(error: APIError, expected: ConsentError) async {
        let viewModel = await loadedViewModel(accept: { _, _ throws(APIError) in throw error })
        viewModel.setGranted(.accessControl, true)

        await viewModel.agree()

        #expect(viewModel.saveError == expected)
        #expect(viewModel.phase == .loaded(Self.policy))
        #expect(viewModel.granted == [.accessControl])
        #expect(viewModel.canAccept)
    }

    @Test("A policy changed while reading reloads it, clears the choices and says why")
    func conflictReloadsPolicy() async {
        let newPolicy = ConsentPolicy(version: 3, items: Self.policy.items)
        var policies = [Self.policy, newPolicy]
        let viewModel = makeViewModel(
            load: { () throws(APIError) in (policies.removeFirst(), nil) },
            accept: { _, _ throws(APIError) in throw .conflict }
        )
        await viewModel.loadPolicy()
        viewModel.setGranted(.accessControl, true)

        await viewModel.agree()

        #expect(viewModel.phase == .loaded(newPolicy))
        #expect(viewModel.granted.isEmpty)
        #expect(viewModel.saveError == .policyChanged)
    }

    @Test("A rejected session on agree signs the member out")
    func agreeUnauthorizedSignsOut() async {
        var signedOut = 0
        let viewModel = await loadedViewModel(accept: { _, _ throws(APIError) in throw .unauthorized }, onUnauthorized: { signedOut += 1 })
        viewModel.setGranted(.accessControl, true)

        await viewModel.agree()

        #expect(signedOut == 1)
    }

    @Test("A second tap while saving doesn't send the consent again")
    func ignoresTapWhileSaving() async {
        let release = AsyncGate()
        var calls = 0
        let viewModel = await loadedViewModel(accept: { _, _ throws(APIError) in
            calls += 1
            await release.wait()
            return Self.record()
        })
        viewModel.setGranted(.accessControl, true)

        let first = Task { await viewModel.agree() }
        while !viewModel.isSaving {
            await Task.yield()
        }
        #expect(!viewModel.canAccept)
        await viewModel.agree()
        await release.open()
        await first.value

        #expect(calls == 1)
    }

    // MARK: - Helpers

    private func makeViewModel(
        load: @escaping ConsentViewModel.Load = { () throws(APIError) in (ConsentViewModelTests.policy, nil) },
        accept: @escaping ConsentViewModel.Accept = { _, _ throws(APIError) in ConsentViewModelTests.record() },
        onAccepted: @escaping (ConsentRecord) async -> Void = { _ in },
        onUnauthorized: @escaping () async -> Void = {}
    ) -> ConsentViewModel {
        ConsentViewModel(
            load: load,
            accept: accept,
            onAccepted: onAccepted,
            onUnauthorized: onUnauthorized
        )
    }

    private func loadedViewModel(
        accept: @escaping ConsentViewModel.Accept = { _, _ throws(APIError) in ConsentViewModelTests.record() },
        onAccepted: @escaping (ConsentRecord) async -> Void = { _ in },
        onUnauthorized: @escaping () async -> Void = {}
    ) async -> ConsentViewModel {
        let viewModel = makeViewModel(accept: accept, onAccepted: onAccepted, onUnauthorized: onUnauthorized)
        await viewModel.loadPolicy()
        return viewModel
    }
}
