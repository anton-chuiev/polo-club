import Foundation
import Observation
import PoloDomain

/// The gate's scan pipeline: decide offline → record locally → nudge the sync engine.
/// The network is never on the path to a decision.
@Observable
final class GateViewModel {
    enum State: Equatable {
        case scanning
        case verifying
        /// `isLogged` is false when the scan couldn't be written to the local log.
        case decided(GateVerdict, isLogged: Bool)
        /// The revocation list or scan log couldn't be read, so no decision was made — the gate fails closed.
        case cannotVerify
    }

    let gateId: String
    private(set) var state = State.scanning

    private let gate: GateDecision
    private let scanLog: any ScanLogRepository
    private let sync: () async -> Void
    private let now: () -> Date
    private let makeEventId: () -> UUID

    /// - Parameter sync: a session that expires during it is handled by `SyncStatusViewModel`,
    ///   which sees every sync run's report.
    init(
        gateId: String,
        gate: GateDecision,
        scanLog: any ScanLogRepository,
        sync: @escaping () async -> Void,
        now: @escaping () -> Date = Date.init,
        makeEventId: @escaping () -> UUID = UUID.init
    ) {
        self.gateId = gateId
        self.gate = gate
        self.scanLog = scanLog
        self.sync = sync
        self.now = now
        self.makeEventId = makeEventId
    }

    var isScanning: Bool {
        state == .scanning
    }

    /// Scans arriving while a result is on screen (or one is being verified) are ignored.
    /// Returns once the follow-up sync has finished; the result is shown before that.
    func handleScan(_ payload: String) async {
        guard state == .scanning else { return }
        state = .verifying

        let scannedAt = now()
        let verdict: GateVerdict
        do {
            verdict = try await gate.decide(payload: payload, at: scannedAt)
        } catch {
            state = .cannotVerify
            return
        }

        let event = ScanEvent(
            id: makeEventId(),
            passId: verdict.decision.pass?.id,
            gateId: gateId,
            scannedAt: scannedAt,
            decision: ScanDecision(verdict.decision)
        )
        let isLogged = (try? await scanLog.record(event)) != nil
        state = .decided(verdict, isLogged: isLogged)

        guard isLogged else { return }
        await sync()
    }

    func nextScan() {
        switch state {
        case .decided, .cannotVerify: state = .scanning
        case .scanning, .verifying: break
        }
    }
}
