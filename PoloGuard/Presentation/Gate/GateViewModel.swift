import Foundation
import Observation
import PoloData
import PoloDomain
import PoloSecurity

/// The gate's scan pipeline: verify offline → record locally → nudge the sync engine.
/// The network is never on the path to a decision.
@Observable
final class GateViewModel {
    enum State: Equatable {
        case scanning
        case verifying
        /// `isLogged` is false when the scan couldn't be written to the local log.
        case decided(AccessDecision, isLogged: Bool)
        /// The cached revocation list couldn't be read, so no decision was made — the gate fails closed.
        case revocationListUnavailable
    }

    let gateId: String
    private(set) var state = State.scanning

    private let verifier: PassVerifier
    private let revocations: any RevocationRepository
    private let scanLog: any ScanLogRepository
    private let sync: () async -> SyncReport
    private let onUnauthorized: () async -> Void
    private let now: () -> Date
    private let makeEventId: () -> UUID

    init(
        gateId: String,
        verifier: PassVerifier,
        revocations: any RevocationRepository,
        scanLog: any ScanLogRepository,
        sync: @escaping () async -> SyncReport,
        onUnauthorized: @escaping () async -> Void,
        now: @escaping () -> Date = Date.init,
        makeEventId: @escaping () -> UUID = UUID.init
    ) {
        self.gateId = gateId
        self.verifier = verifier
        self.revocations = revocations
        self.scanLog = scanLog
        self.sync = sync
        self.onUnauthorized = onUnauthorized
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

        let revokedPassIds: Set<UUID>
        do {
            revokedPassIds = try await revocations.revokedPassIds()
        } catch {
            state = .revocationListUnavailable
            return
        }

        let scannedAt = now()
        let decision = verifier.verify(payload, at: scannedAt, revokedPassIds: revokedPassIds)
        let event = ScanEvent(
            id: makeEventId(),
            passId: decision.passId,
            gateId: gateId,
            scannedAt: scannedAt,
            decision: ScanDecision(decision)
        )
        let isLogged = (try? await scanLog.record(event)) != nil
        state = .decided(decision, isLogged: isLogged)

        guard isLogged else { return }
        if await sync().outcome == .failed(.unauthorized) {
            await onUnauthorized()
        }
    }

    func nextScan() {
        switch state {
        case .decided, .revocationListUnavailable: state = .scanning
        case .scanning, .verifying: break
        }
    }
}

private extension AccessDecision {
    /// Only an allowed pass is known to be genuine; a denied code's pass id can't be trusted.
    var passId: UUID? {
        guard case .allow(let pass) = self else { return nil }
        return pass.id
    }
}
