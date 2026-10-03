import Foundation
import Observation
import PoloData

/// Two-step OTP sign-in: the phone number asks for a code, the code signs the member in.
@Observable
final class SignInViewModel {
    enum Step: Equatable {
        case phone
        case code(phone: String)
    }

    enum State: Equatable {
        case idle
        case sending
        case failed(SignInError)
    }

    typealias RequestCode = (_ phone: String) async throws(APIError) -> Void
    typealias VerifyCode = (_ phone: String, _ code: String) async throws(APIError) -> MemberSession

    static let codeLength = 6

    var phoneInput = ""
    var code = ""
    private(set) var step = Step.phone
    private(set) var state = State.idle

    private let requestCode: RequestCode
    private let verifyCode: VerifyCode
    private let onSignedIn: (MemberSession) async -> Void

    init(requestCode: @escaping RequestCode, verifyCode: @escaping VerifyCode, onSignedIn: @escaping (MemberSession) async -> Void) {
        self.requestCode = requestCode
        self.verifyCode = verifyCode
        self.onSignedIn = onSignedIn
    }

    /// Shown under the field only once the member has typed something.
    var isPhoneInvalid: Bool {
        !phoneInput.isEmpty && PhoneNumber.normalized(phoneInput) == nil
    }

    var canRequestCode: Bool {
        step == .phone && PhoneNumber.normalized(phoneInput) != nil && state != .sending
    }

    var canVerify: Bool {
        guard case .code = step, state != .sending else { return false }
        return code.count == Self.codeLength && code.allSatisfy { $0.isASCII && $0.isNumber }
    }

    func sendCode() async {
        guard canRequestCode, let phone = PhoneNumber.normalized(phoneInput) else { return }
        await send(.unavailable) { () throws(APIError) in
            try await requestCode(phone)
            code = ""
            step = .code(phone: phone)
        }
    }

    func verify() async {
        guard canVerify, case .code(let phone) = step else { return }
        let code = code
        await send(.invalidCode) { () throws(APIError) in
            let session = try await verifyCode(phone, code)
            self.code = ""
            await onSignedIn(session)
        }
    }

    func resendCode() async {
        guard case .code(let phone) = step, state != .sending else { return }
        await send(.unavailable) { () throws(APIError) in
            try await requestCode(phone)
            code = ""
        }
    }

    func changeNumber() {
        guard state != .sending else { return }
        code = ""
        step = .phone
        state = .idle
    }

    /// Runs one request with the shared busy/error handling. `unauthorized` is what a 401 means for this call.
    private func send(_ unauthorized: SignInError, _ operation: () async throws(APIError) -> Void) async {
        state = .sending
        do {
            try await operation()
            state = .idle
        } catch .cancelled {
            state = .idle
        } catch {
            state = .failed(SignInError(error, unauthorized: unauthorized))
        }
    }
}

enum SignInError: Error, Equatable, LocalizedError {
    case invalidCode
    case offline
    case unavailable

    init(_ error: APIError, unauthorized: SignInError) {
        switch error {
        // The OTP endpoints don't take a token, so a 401 is about the code, not a session.
        case .unauthorized: self = unauthorized
        case .offline: self = .offline
        default: self = .unavailable
        }
    }

    var errorDescription: String? {
        switch self {
        case .invalidCode: "That code is incorrect or has expired. Check it or send a new one."
        case .offline: "No connection. Signing in needs the network."
        case .unavailable: "The club server isn't responding. Try again in a moment."
        }
    }
}
