import Foundation
import PoloData
import Testing
@testable import PoloMember

@MainActor
struct SignInViewModelTests {
    let session = MemberSession(
        tokens: AuthTokens(accessToken: "access", refreshToken: "refresh"),
        memberId: UUID(uuidString: "6F1C2D3E-0001-4A5B-9C8D-000000000001")!
    )

    // MARK: - Phone step

    @Test("Sending a code uses the normalised number and moves to the code step")
    func sendCodeMovesToCodeStep() async {
        var requested: [String] = []
        let viewModel = makeViewModel(requestCode: { phone throws(APIError) in requested.append(phone) })
        viewModel.phoneInput = "082 000 0001"

        await viewModel.sendCode()

        #expect(requested == ["+27820000001"])
        #expect(viewModel.step == .code(phone: "+27820000001"))
        #expect(viewModel.state == .idle)
    }

    @Test("An invalid number sends nothing and is flagged once typed", arguments: ["", "12345"])
    func invalidNumberSendsNothing(input: String) async {
        var calls = 0
        let viewModel = makeViewModel(requestCode: { _ throws(APIError) in calls += 1 })
        viewModel.phoneInput = input

        await viewModel.sendCode()

        #expect(calls == 0)
        #expect(!viewModel.canRequestCode)
        #expect(viewModel.isPhoneInvalid == !input.isEmpty)
        #expect(viewModel.step == .phone)
    }

    @Test(
        "A failed code request stays on the phone step and shows why",
        arguments: [(APIError.offline, SignInError.offline), (.server(status: 500, code: nil), .unavailable)]
    )
    func sendCodeFailure(error: APIError, expected: SignInError) async {
        let viewModel = makeViewModel(requestCode: { _ throws(APIError) in throw error })
        viewModel.phoneInput = "0820000001"

        await viewModel.sendCode()

        #expect(viewModel.state == .failed(expected))
        #expect(viewModel.step == .phone)
    }

    // MARK: - Code step

    @Test("A correct code hands the session on and clears the code")
    func verifyHandsSessionOn() async {
        var verified: [(String, String)] = []
        var signedIn: [MemberSession] = []
        let session = session
        let viewModel = await codeStepViewModel(
            verifyCode: { phone, code throws(APIError) in
                verified.append((phone, code))
                return session
            },
            onSignedIn: { signedIn.append($0) }
        )
        viewModel.code = "123456"

        await viewModel.verify()

        #expect(verified.map(\.0) == ["+27820000001"])
        #expect(verified.map(\.1) == ["123456"])
        #expect(signedIn == [session])
        #expect(viewModel.code.isEmpty)
    }

    @Test("Only six digits can be verified", arguments: ["", "12345", "1234567", "12345a"])
    func requiresSixDigits(code: String) async {
        var calls = 0
        let session = session
        let viewModel = await codeStepViewModel(verifyCode: { _, _ throws(APIError) in
            calls += 1
            return session
        })
        viewModel.code = code

        await viewModel.verify()

        #expect(!viewModel.canVerify)
        #expect(calls == 0)
    }

    @Test(
        "A failed verification shows why",
        arguments: [
            (APIError.unauthorized, SignInError.invalidCode),
            (.offline, .offline),
            (.server(status: 503, code: nil), .unavailable),
            (.transport(.timedOut), .unavailable),
        ]
    )
    func verifyFailure(error: APIError, expected: SignInError) async {
        let viewModel = await codeStepViewModel(verifyCode: { _, _ throws(APIError) in throw error })
        viewModel.code = "000000"

        await viewModel.verify()

        #expect(viewModel.state == .failed(expected))
        #expect(viewModel.step == .code(phone: "+27820000001"))
    }

    @Test("A cancelled verification returns to idle without an error")
    func cancelledReturnsToIdle() async {
        let viewModel = await codeStepViewModel(verifyCode: { _, _ throws(APIError) in throw .cancelled })
        viewModel.code = "123456"

        await viewModel.verify()

        #expect(viewModel.state == .idle)
    }

    @Test("A second tap while verifying doesn't send another request")
    func ignoresTapWhileVerifying() async {
        let release = AsyncGate()
        var calls = 0
        let session = session
        let viewModel = await codeStepViewModel(verifyCode: { _, _ throws(APIError) in
            calls += 1
            await release.wait()
            return session
        })
        viewModel.code = "123456"

        let first = Task { await viewModel.verify() }
        while viewModel.state != .sending {
            await Task.yield()
        }
        await viewModel.verify()
        await viewModel.resendCode()
        viewModel.changeNumber()
        await release.open()
        await first.value

        #expect(calls == 1)
        #expect(viewModel.step == .code(phone: "+27820000001"))
    }

    @Test("Resending asks for a new code for the same number and clears the typed one")
    func resendRequestsAgain() async {
        var requested: [String] = []
        let viewModel = await codeStepViewModel(requestCode: { phone throws(APIError) in requested.append(phone) })
        viewModel.code = "999"

        await viewModel.resendCode()

        #expect(requested == ["+27820000001", "+27820000001"])
        #expect(viewModel.code.isEmpty)
        #expect(viewModel.state == .idle)
    }

    @Test("Changing the number goes back to the phone step and keeps what was typed")
    func changeNumberGoesBack() async {
        let viewModel = await codeStepViewModel(verifyCode: { _, _ throws(APIError) in throw .unauthorized })
        viewModel.code = "000000"
        await viewModel.verify()

        viewModel.changeNumber()

        #expect(viewModel.step == .phone)
        #expect(viewModel.phoneInput == "082 000 0001")
        #expect(viewModel.code.isEmpty)
        #expect(viewModel.state == .idle)
    }

    // MARK: - Helpers

    private func makeViewModel(
        requestCode: @escaping SignInViewModel.RequestCode = { _ throws(APIError) in },
        verifyCode: @escaping SignInViewModel.VerifyCode = { _, _ throws(APIError) in throw .unauthorized },
        onSignedIn: @escaping (MemberSession) async -> Void = { _ in }
    ) -> SignInViewModel {
        SignInViewModel(requestCode: requestCode, verifyCode: verifyCode, onSignedIn: onSignedIn)
    }

    /// A view model that has already requested a code for Thandi's number.
    private func codeStepViewModel(
        requestCode: @escaping SignInViewModel.RequestCode = { _ throws(APIError) in },
        verifyCode: @escaping SignInViewModel.VerifyCode = { _, _ throws(APIError) in throw .unauthorized },
        onSignedIn: @escaping (MemberSession) async -> Void = { _ in }
    ) async -> SignInViewModel {
        let viewModel = makeViewModel(requestCode: requestCode, verifyCode: verifyCode, onSignedIn: onSignedIn)
        viewModel.phoneInput = "082 000 0001"
        await viewModel.sendCode()
        return viewModel
    }
}
