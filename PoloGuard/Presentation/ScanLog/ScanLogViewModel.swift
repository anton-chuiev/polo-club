import Observation
import PoloDomain

/// The guard's recent scans with their upload state, read from the local log.
@Observable
final class ScanLogViewModel {
    enum State: Equatable {
        case loading
        case loaded([ScanLogEntry])
        case failed
    }

    private(set) var state = State.loading

    private let scanLog: any ScanLogRepository
    private let limit: Int

    init(scanLog: any ScanLogRepository, limit: Int = 100) {
        self.scanLog = scanLog
        self.limit = limit
    }

    func load() async {
        do {
            state = .loaded(try await scanLog.recent(limit: limit))
        } catch {
            state = .failed
        }
    }
}
