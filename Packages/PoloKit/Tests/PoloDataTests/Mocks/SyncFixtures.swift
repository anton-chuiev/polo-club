import Foundation
import PoloData
import PoloDomain
import PoloMockServer

extension ScanEvent {
    /// A scan `offset` seconds after a fixed reference date, so ordering is deterministic.
    static func fixture(
        offset: TimeInterval = 0,
        passId: UUID? = UUID(),
        decision: ScanDecision = .allowed
    ) -> ScanEvent {
        ScanEvent(
            id: UUID(),
            passId: passId,
            gateId: "main-gate",
            scannedAt: Date(timeIntervalSinceReferenceDate: 800_000_000 + offset),
            decision: decision
        )
    }
}

/// Wire JSON for the sync endpoints, as the server sends it.
enum SyncWire {
    static func revocations(_ passIds: [UUID] = [], cursor: Int) -> MockResponse {
        let ids = passIds.map { #""\#($0.uuidString)""# }.joined(separator: ",")
        return MockResponse(status: 200, json: #"{"passIds":[\#(ids)],"cursor":\#(cursor)}"#)
    }

    static func uploadResult(accepted: [UUID], duplicates: [UUID] = []) -> MockResponse {
        let accepted = accepted.map { #""\#($0.uuidString)""# }.joined(separator: ",")
        let duplicates = duplicates.map { #""\#($0.uuidString)""# }.joined(separator: ",")
        return MockResponse(status: 200, json: #"{"accepted":[\#(accepted)],"duplicates":[\#(duplicates)]}"#)
    }

    /// Event ids in an uploaded `POST /scan-events` body, in order.
    static func uploadedIds(_ request: MockRequest) -> [UUID] {
        guard let body = request.body,
              let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let events = json["events"] as? [[String: Any]]
        else { return [] }
        return events.compactMap { ($0["id"] as? String).flatMap(UUID.init) }
    }

    /// Accepts every uploaded event.
    static func acceptAll(_ request: MockRequest) -> MockResponse {
        uploadResult(accepted: uploadedIds(request))
    }
}

/// Parks every `sleep` until the test advances it, and records what was asked for.
actor ManualSleeper {
    private(set) var requested: [Duration] = []
    private var parked: [CheckedContinuation<Void, Never>] = []
    private var watchers: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []

    func sleep(for duration: Duration) async {
        requested.append(duration)
        let ready = watchers.filter { requested.count >= $0.count }
        watchers.removeAll { requested.count >= $0.count }
        ready.forEach { $0.continuation.resume() }
        await withCheckedContinuation { parked.append($0) }
    }

    /// Lets every parked sleeper return.
    func advance() {
        parked.forEach { $0.resume() }
        parked.removeAll()
    }

    /// Returns once `count` sleeps have been requested in total.
    func waitForRequests(_ count: Int) async {
        guard requested.count < count else { return }
        await withCheckedContinuation { watchers.append((count, $0)) }
    }
}
