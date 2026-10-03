import Foundation
import Observation
import PoloData

@Observable
final class SignInViewModel {
    enum State: Equatable {
        case idle
        case signingIn
        case failed(SignInError)
    }

    typealias Authenticate = (_ gateId: String, _ pin: String) async throws(APIError) -> GuardSession

    var gateId = ""
    var pin = ""
    private(set) var state = State.idle

    private let authenticate: Authenticate
    private let onSignedIn: (GuardSession) async -> Void

    init(authenticate: @escaping Authenticate, onSignedIn: @escaping (GuardSession) async -> Void) {
        self.authenticate = authenticate
        self.onSignedIn = onSignedIn
    }

    var canSubmit: Bool {
        !trimmedGateId.isEmpty && !pin.isEmpty && state != .signingIn
    }

    func signIn() async {
        guard canSubmit else { return }
        state = .signingIn
        do {
            let session = try await authenticate(trimmedGateId, pin)
            pin = ""
            state = .idle
            await onSignedIn(session)
        } catch .cancelled {
            state = .idle
        } catch {
            state = .failed(SignInError(error))
        }
    }

    private var trimmedGateId: String {
        gateId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

enum SignInError: Error, Equatable, LocalizedError {
    case invalidCredentials
    case offline
    case unavailable

    init(_ error: APIError) {
        switch error {
        // `/guard/session` doesn't require a token, so a 401 can only mean a wrong gate or PIN.
        case .unauthorized: self = .invalidCredentials
        case .offline: self = .offline
        default: self = .unavailable
        }
    }

    var errorDescription: String? {
        switch self {
        case .invalidCredentials: "Unknown gate or wrong PIN."
        case .offline: "No connection. The first sign-in at a gate needs the network; after that, scanning works offline."
        case .unavailable: "The club server isn't responding. Try again in a moment."
        }
    }
}
