import Foundation

/// `APIClient` over `URLSession`. In the demo the session is wired to the in-process mock server,
/// but nothing here knows that — swapping in a real backend is a base URL change.
public struct HTTPAPIClient: APIClient {
    private let session: URLSession
    private let baseURL: URL
    private let auth: AuthSession

    public init(session: URLSession, baseURL: URL, auth: AuthSession) {
        self.session = session
        self.baseURL = baseURL
        self.auth = auth
    }

    public func send<Response: Sendable>(_ endpoint: Endpoint<Response>) async throws(APIError) -> Response {
        guard endpoint.requiresAuth else { return try await perform(endpoint, token: nil) }
        // No session yet: fail locally instead of sending a request the server would reject.
        guard let token = await auth.accessToken else { throw .unauthorized }

        do {
            return try await perform(endpoint, token: token)
        } catch .unauthorized {
            // The server is the only judge of token validity: on 401, get a fresh token and retry once.
            // A second 401 propagates — no refresh loop.
            let fresh = try await auth.accessToken(replacing: token) { refreshToken throws(APIError) in
                try await perform(PoloAPI.refresh(refreshToken: refreshToken), token: nil)
            }
            return try await perform(endpoint, token: fresh)
        }
    }

    private func perform<Response>(_ endpoint: Endpoint<Response>, token: String?) async throws(APIError) -> Response {
        let request = try makeRequest(for: endpoint, token: token)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            throw APIError(error)
        } catch {
            throw .transport(.unknown)
        }

        guard let http = response as? HTTPURLResponse else { throw .transport(.badServerResponse) }
        guard (200..<300).contains(http.statusCode) else { throw APIError(status: http.statusCode, body: data) }

        do {
            return try endpoint.decode(data)
        } catch {
            throw .decoding
        }
    }

    private func makeRequest<Response>(for endpoint: Endpoint<Response>, token: String?) throws(APIError) -> URLRequest {
        guard var components = URLComponents(
            url: baseURL.appending(path: endpoint.path),
            resolvingAgainstBaseURL: false
        ) else { throw .invalidRequest }
        if !endpoint.query.isEmpty {
            components.queryItems = endpoint.query
        }
        guard let url = components.url else { throw .invalidRequest }

        var request = URLRequest(url: url)
        request.httpMethod = endpoint.method.rawValue
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        if let body = endpoint.body {
            do {
                request.httpBody = try JSONCoding.encoder.encode(body)
            } catch {
                throw .invalidRequest
            }
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return request
    }
}
