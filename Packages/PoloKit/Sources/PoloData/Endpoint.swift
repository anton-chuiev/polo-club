import Foundation

public enum HTTPMethod: String, Sendable {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case delete = "DELETE"
}

/// A typed description of one API call: where it goes and how its response becomes a domain value.
/// Concrete endpoints are built by `PoloAPI`.
public struct Endpoint<Response: Sendable>: Sendable {
    public let method: HTTPMethod
    public let path: String
    public let query: [URLQueryItem]
    public let requiresAuth: Bool
    let body: (any Encodable & Sendable)?
    /// Decodes the wire DTO and maps it to the domain type; throws on either step.
    let decode: @Sendable (Data) throws -> Response

    init(
        method: HTTPMethod,
        path: String,
        query: [URLQueryItem] = [],
        body: (any Encodable & Sendable)? = nil,
        requiresAuth: Bool,
        decode: @escaping @Sendable (Data) throws -> Response
    ) {
        self.method = method
        self.path = path
        self.query = query
        self.body = body
        self.requiresAuth = requiresAuth
        self.decode = decode
    }
}

extension Endpoint where Response == Void {
    init(method: HTTPMethod, path: String, body: (any Encodable & Sendable)? = nil, requiresAuth: Bool) {
        self.init(method: method, path: path, body: body, requiresAuth: requiresAuth) { _ in }
    }
}

extension Endpoint {
    /// Decodes `DTO` from the body and maps it with `transform`.
    init<DTO: Decodable & Sendable>(
        method: HTTPMethod,
        path: String,
        query: [URLQueryItem] = [],
        body: (any Encodable & Sendable)? = nil,
        requiresAuth: Bool,
        dto: DTO.Type,
        transform: @escaping @Sendable (DTO) throws -> Response
    ) {
        self.init(method: method, path: path, query: query, body: body, requiresAuth: requiresAuth) { data in
            try transform(JSONCoding.decoder.decode(DTO.self, from: data))
        }
    }
}
