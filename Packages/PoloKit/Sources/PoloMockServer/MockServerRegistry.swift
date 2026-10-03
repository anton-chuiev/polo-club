import Foundation
import os

/// `URLProtocol` instances are created by the URL loading system, so they can't be handed a server directly.
/// Each mock session carries an id header; `MockURLProtocol` looks its handler up here.
final class MockServerRegistry: Sendable {
    static let shared = MockServerRegistry()

    private let handlers = OSAllocatedUnfairLock<[String: MockHandler]>(initialState: [:])

    func register(_ handler: @escaping MockHandler, for id: String) {
        handlers.withLock { $0[id] = handler }
    }

    func handler(for id: String) -> MockHandler? {
        handlers.withLock { $0[id] }
    }
}
