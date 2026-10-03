import Foundation

/// Every failure `APIClient` can surface. Sync code keys on `.offline` to decide "retry later".
public enum APIError: Error, Equatable, Sendable {
    /// No connectivity — the request never reached the server.
    case offline
    case unauthorized
    case notFound
    case conflict
    /// Any other non-2xx response; `code` comes from the server's error envelope when present.
    case server(status: Int, code: String?)
    /// The response body didn't match the expected wire shape.
    case decoding
    /// The request couldn't be built (bad path or unencodable body) — a programming error.
    case invalidRequest
    /// The caller's task was cancelled — a lifecycle event, not a failure to show the user.
    case cancelled
    /// A transport failure other than lost connectivity (timeout, TLS, cancellation…).
    case transport(URLError.Code)
}

extension APIError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .offline: "You're offline. Changes will sync when the connection is back."
        case .unauthorized: "Your session has expired. Please sign in again."
        case .notFound: "The requested item wasn't found."
        case .conflict: "This item was changed elsewhere."
        case .server(let status, _): "The club server returned an error (\(status))."
        case .decoding: "The club server sent an unexpected response."
        case .invalidRequest: "The request couldn't be created."
        case .cancelled: "The request was cancelled."
        case .transport: "The connection to the club server failed."
        }
    }
}

extension APIError {
    init(_ error: URLError) {
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
            self = .offline
        case .cancelled:
            self = .cancelled
        default:
            self = .transport(error.code)
        }
    }

    init(status: Int, body: Data) {
        switch status {
        case 401: self = .unauthorized
        case 404: self = .notFound
        case 409: self = .conflict
        default:
            let envelope = try? JSONCoding.decoder.decode(ErrorEnvelopeDTO.self, from: body)
            self = .server(status: status, code: envelope?.error.code)
        }
    }
}
