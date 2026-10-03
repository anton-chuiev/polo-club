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
    let recorder = RequestRecorder()

    init(token: String? = "test-token", respond: @escaping @Sendable (MockRequest) throws -> MockResponse) {
        let recorder = recorder
        let session = MockURLProtocol.makeSession { request in
            await recorder.record(request)
            return try respond(request)
        }
        client = HTTPAPIClient(session: session, baseURL: URL(string: "https://api.poloclub.test")!) { token }
    }

    /// The single request the stub received.
    var request: MockRequest? {
        get async { await recorder.requests.first }
    }
}
