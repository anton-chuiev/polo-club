import Foundation

/// Intercepts requests of a mock session and answers them with the session's registered handler.
///
/// `@unchecked Sendable`: the URL loading system calls `startLoading`/`stopLoading` on one thread,
/// and `loading` is only touched from those two methods.
public final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    static let handlerHeader = "X-Mock-Server"

    private var loading: Task<Void, Never>?

    /// A session whose every request is answered by `handler`. Each call gets its own handler,
    /// so parallel tests never share state.
    public static func makeSession(handler: @escaping MockHandler) -> URLSession {
        let id = UUID().uuidString
        MockServerRegistry.shared.register(handler, for: id)

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        configuration.httpAdditionalHeaders = [handlerHeader: id]
        return URLSession(configuration: configuration)
    }

    override public class func canInit(with request: URLRequest) -> Bool {
        request.value(forHTTPHeaderField: handlerHeader) != nil
    }

    override public class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override public func startLoading() {
        guard let id = request.value(forHTTPHeaderField: Self.handlerHeader),
              let handler = MockServerRegistry.shared.handler(for: id),
              let url = request.url
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        let mockRequest = MockRequest(request, url: url)

        loading = Task {
            do {
                let response = try await handler(mockRequest)
                // After `stopLoading` the protocol must not talk to its client again.
                guard !Task.isCancelled else { return }
                finish(with: response, url: url)
            } catch {
                guard !Task.isCancelled else { return }
                client?.urlProtocol(self, didFailWithError: error as? URLError ?? URLError(.unknown))
            }
        }
    }

    override public func stopLoading() {
        loading?.cancel()
    }

    private func finish(with response: MockResponse, url: URL) {
        guard let http = HTTPURLResponse(
            url: url,
            statusCode: response.status,
            httpVersion: "HTTP/1.1",
            headerFields: response.headers
        ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: response.body)
        client?.urlProtocolDidFinishLoading(self)
    }
}

private extension MockRequest {
    init(_ request: URLRequest, url: URL) {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        self.init(
            method: request.httpMethod ?? "GET",
            path: url.path(),
            query: Dictionary(items.map { ($0.name, $0.value ?? "") }) { _, last in last },
            headers: request.allHTTPHeaderFields ?? [:],
            // URLSession hands protocols the body as a stream, not as `httpBody`.
            body: request.httpBody ?? request.httpBodyStream?.readAll()
        )
    }
}

private extension InputStream {
    func readAll() -> Data {
        open()
        defer { close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while hasBytesAvailable {
            let count = read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return data
    }
}
