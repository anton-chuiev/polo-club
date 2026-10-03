import Foundation

/// The seam between repositories and the network. Repositories (and their tests) depend on this protocol only.
public protocol APIClient: Sendable {
    func send<Response: Sendable>(_ endpoint: Endpoint<Response>) async throws(APIError) -> Response
}
