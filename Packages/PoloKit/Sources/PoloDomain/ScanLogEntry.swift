import Foundation

/// A scan as the guard's log shows it: the event plus whether it has reached the server yet.
public struct ScanLogEntry: Identifiable, Hashable, Sendable {
    public enum SyncState: Hashable, Sendable {
        case pending
        case synced(at: Date)
    }

    public let event: ScanEvent
    public let syncState: SyncState

    public var id: UUID { event.id }

    public init(event: ScanEvent, syncState: SyncState) {
        self.event = event
        self.syncState = syncState
    }
}
