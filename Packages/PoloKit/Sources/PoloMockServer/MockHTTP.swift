import Foundation
import PoloData

/// Answers one mock request. Throwing a `URLError` simulates a transport failure (e.g. no connectivity).
public typealias MockHandler = @Sendable (MockRequest) async throws -> MockResponse

/// A transport-free view of an HTTP request, so routing can be tested without `URLProtocol`.
public struct MockRequest: Sendable {
    public let method: String
    public let path: String
    public let query: [String: String]
    /// Keys are lowercased — HTTP header names are case-insensitive.
    public let headers: [String: String]
    public let body: Data?

    public init(
        method: String,
        path: String,
        query: [String: String] = [:],
        headers: [String: String] = [:],
        body: Data? = nil
    ) {
        self.method = method
        self.path = path
        self.query = query
        self.headers = Dictionary(headers.map { ($0.key.lowercased(), $0.value) }) { _, last in last }
        self.body = body
    }

    public func header(_ name: String) -> String? {
        headers[name.lowercased()]
    }
}

public struct MockResponse: Sendable {
    public let status: Int
    public let headers: [String: String]
    public let body: Data

    public init(status: Int, headers: [String: String] = [:], body: Data = Data()) {
        self.status = status
        self.headers = headers
        self.body = body
    }

    /// A response with a raw JSON body — handy for canned test stubs.
    public init(status: Int, json: String) {
        self.init(status: status, headers: ["Content-Type": "application/json"], body: Data(json.utf8))
    }

    public static let noContent = MockResponse(status: 204)

    static func encoding(_ value: some Encodable, status: Int = 200) -> MockResponse {
        guard let body = try? JSONCoding.encoder.encode(value) else {
            return error(status: 500, code: "encoding_failed", message: "The mock server couldn't encode its response.")
        }
        return MockResponse(status: status, headers: ["Content-Type": "application/json"], body: body)
    }

    public static func error(status: Int, code: String, message: String) -> MockResponse {
        encoding(ErrorEnvelopeDTO(code: code, message: message), status: status)
    }
}
