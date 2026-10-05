import Foundation

/// The member's data rights that need the server: a copy of what the club holds, and erasure.
/// Online only — there is nothing to queue: the member waits for the answer.
public struct AccountRepository: Sendable {
    private let api: any APIClient

    public init(api: any APIClient) {
        self.api = api
    }

    /// The club's export document, as JSON bytes. Not parsed: the app hands it to the member unchanged.
    public func exportData() async throws(APIError) -> Data {
        try await api.send(PoloAPI.dataExport)
    }

    /// After success the session is dead on the server; the caller wipes everything kept on the device.
    public func deleteAccount() async throws(APIError) {
        try await api.send(PoloAPI.deleteAccount)
    }
}
