import Foundation
import PoloData
import PoloMockServer

/// Records every request that reached the stub, in order.
actor RequestRecorder {
    private(set) var requests: [MockRequest] = []

    func record(_ request: MockRequest) {
        requests.append(request)
    }
}

/// An `HTTPAPIClient` whose session is answered by a canned stub — no server logic, no network.
struct StubbedClient {
    let client: HTTPAPIClient
    let auth: AuthSession
    let recorder = RequestRecorder()

    init(tokens: AuthTokens? = .stale, respond: @escaping @Sendable (MockRequest) async throws -> MockResponse) {
        let recorder = recorder
        let session = MockURLProtocol.makeSession { request in
            await recorder.record(request)
            return try await respond(request)
        }
        auth = AuthSession(tokens: tokens)
        client = HTTPAPIClient(session: session, baseURL: URL(string: "https://api.poloclub.test")!, auth: auth)
    }

    /// Requests that reached the stub at `path`.
    func requests(to path: String) async -> [MockRequest] {
        await recorder.requests.filter { $0.path == path }
    }

    /// The single request the stub received.
    var request: MockRequest? {
        get async { await recorder.requests.first }
    }
}

extension AuthTokens {
    static let stale = AuthTokens(accessToken: "access-1", refreshToken: "refresh-1")
    static let fresh = AuthTokens(accessToken: "access-2", refreshToken: "refresh-2")

    /// Wire JSON for this pair, as `/auth/refresh` returns it.
    var json: String {
        #"{"accessToken":"\#(accessToken)","refreshToken":"\#(refreshToken)"}"#
    }
}
