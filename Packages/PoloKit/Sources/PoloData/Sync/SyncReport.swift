/// What one sync run achieved. Counts are kept even when a later step fails.
public struct SyncReport: Equatable, Sendable {
    public enum Outcome: Equatable, Sendable {
        case completed
        /// No connectivity — an expected state for a gate, not an error. Nothing was lost.
        case offline
        case failed(APIError)
        /// The on-device store couldn't be read or written.
        case storageFailed
    }

    public var revocationsAdded = 0
    public var eventsUploaded = 0
    public var outcome = Outcome.completed

    public init(revocationsAdded: Int = 0, eventsUploaded: Int = 0, outcome: Outcome = .completed) {
        self.revocationsAdded = revocationsAdded
        self.eventsUploaded = eventsUploaded
        self.outcome = outcome
    }
}
