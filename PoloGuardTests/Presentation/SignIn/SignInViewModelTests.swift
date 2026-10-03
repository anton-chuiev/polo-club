import Foundation
import PoloData
import Testing
@testable import PoloGuard

@MainActor
struct SignInViewModelTests {
    let session = GuardSession(tokens: AuthTokens(accessToken: "access", refreshToken: "refresh"), gateId: "main-gate")

    @Test("A successful sign-in hands the session on and clears the PIN")
    func successHandsSessionOn() async {
        var signedIn: [GuardSession] = []
        var requested: [(String, String)] = []
        let session = session
        let viewModel = SignInViewModel(
            authenticate: { gateId, pin throws(APIError) in
                requested.append((gateId, pin))
                return session
            },
            onSignedIn: { signedIn.append($0) }
        )
        viewModel.gateId = "  Main-Gate "
        viewModel.pin = "4321"

        await viewModel.signIn()

        #expect(signedIn == [session])
        #expect(requested.map(\.0) == ["main-gate"])
        #expect(requested.map(\.1) == ["4321"])
        #expect(viewModel.pin.isEmpty)
        #expect(viewModel.state == .idle)
    }

    @Test(
        "A failed sign-in shows why",
        arguments: [
            (APIError.unauthorized, SignInError.invalidCredentials),
            (.offline, .offline),
            (.server(status: 503, code: nil), .unavailable),
            (.transport(.timedOut), .unavailable),
        ]
    )
    func failureShowsReason(error: APIError, expected: SignInError) async {
        let viewModel = filledViewModel { _, _ throws(APIError) in throw error }

        await viewModel.signIn()

        #expect(viewModel.state == .failed(expected))
    }

    @Test("A cancelled sign-in returns to idle without an error")
    func cancelledReturnsToIdle() async {
        let viewModel = filledViewModel { _, _ throws(APIError) in throw .cancelled }

        await viewModel.signIn()

        #expect(viewModel.state == .idle)
    }

    @Test("Sign-in needs both a gate id and a PIN", arguments: [("", "4321"), ("   ", "4321"), ("main-gate", "")])
    func requiresBothFields(gateId: String, pin: String) async {
        var calls = 0
        let session = session
        let viewModel = SignInViewModel(
            authenticate: { _, _ throws(APIError) in
                calls += 1
                return session
            },
            onSignedIn: { _ in }
        )
        viewModel.gateId = gateId
        viewModel.pin = pin

        await viewModel.signIn()

        #expect(!viewModel.canSubmit)
        #expect(calls == 0)
    }

    @Test("A second tap while signing in doesn't send another request")
    func ignoresTapWhileSigningIn() async {
        let release = AsyncGate()
        var calls = 0
        let session = session
        let viewModel = filledViewModel { _, _ throws(APIError) in
            calls += 1
            await release.wait()
            return session
        }

        let first = Task { await viewModel.signIn() }
        while viewModel.state != .signingIn {
            await Task.yield()
        }
        await viewModel.signIn()
        await release.open()
        await first.value

        #expect(calls == 1)
        #expect(viewModel.state == .idle)
    }

    private func filledViewModel(authenticate: @escaping SignInViewModel.Authenticate) -> SignInViewModel {
        let viewModel = SignInViewModel(authenticate: authenticate, onSignedIn: { _ in })
        viewModel.gateId = "main-gate"
        viewModel.pin = "4321"
        return viewModel
    }
}
