import Foundation
import PoloDomain
import Testing

struct GateDecisionTests {
    let window: TimeInterval = 600

    func makeGate(
        verifier: VerifierStub = VerifierStub(.allow(.fixture())),
        revocations: RevocationsStub = RevocationsStub(),
        scanLog: ScanLogStub = ScanLogStub()
    ) -> GateDecision {
        GateDecision(verifier: verifier, revocations: revocations, scanLog: scanLog, reentryWindow: window)
    }

    // MARK: - Scanned code

    @Test("An allowed code with no recent entry is allowed")
    func allowsFirstEntry() async throws {
        let pass = Pass.fixture()

        let verdict = try await makeGate(verifier: VerifierStub(.allow(pass))).decide(payload: "code", at: now)

        #expect(verdict == GateVerdict(decision: .allow(pass)))
    }

    @Test("The verifier checks the code against the cached revocation list")
    func passesRevocationsToVerifier() async throws {
        let revoked: Set<UUID> = [UUID()]
        let verifier = VerifierStub(.allow(.fixture()))

        _ = try await makeGate(verifier: verifier, revocations: RevocationsStub(result: .success(revoked)))
            .decide(payload: "code", at: now)

        #expect(verifier.receivedRevocations == revoked)
    }

    @Test("A pass let in within the window is refused as already entered, with the earlier entry")
    func refusesReentry() async throws {
        let pass = Pass.fixture()
        let earlier = ScanEvent.allowed(pass, at: now.addingTimeInterval(-120))
        let scanLog = ScanLogStub(earlierEntry: .success(earlier))

        let verdict = try await makeGate(verifier: VerifierStub(.allow(pass)), scanLog: scanLog)
            .decide(payload: "code", at: now)

        #expect(verdict == GateVerdict(decision: .deny(.alreadyEntered, pass: pass), earlierEntry: earlier))
    }

    @Test("Anti-passback looks back exactly one window for this pass")
    func queriesOneWindowBack() async throws {
        let pass = Pass.fixture()
        let scanLog = ScanLogStub()

        _ = try await makeGate(verifier: VerifierStub(.allow(pass)), scanLog: scanLog).decide(payload: "code", at: now)

        let query = try #require(await scanLog.queries.first)
        #expect(query.passId == pass.id)
        #expect(query.after == now.addingTimeInterval(-window))
    }

    @Test("A denied code is reported as is, without consulting the log")
    func denialSkipsAntiPassback() async throws {
        let denial = AccessDecision.deny(.staleCode, pass: .fixture())
        let scanLog = ScanLogStub()

        let verdict = try await makeGate(verifier: VerifierStub(denial), scanLog: scanLog).decide(payload: "code", at: now)

        #expect(verdict == GateVerdict(decision: denial))
        #expect(await scanLog.queries.isEmpty)
    }

    // MARK: - Fail closed

    @Test("An unreadable revocation list gives no decision")
    func failsClosedOnRevocations() async {
        let gate = makeGate(revocations: RevocationsStub(result: .failure(StubError())))

        await #expect(throws: GateDecisionError.localDataUnavailable) {
            try await gate.decide(payload: "code", at: now)
        }
    }

    @Test("An unreadable scan log gives no decision rather than skipping anti-passback")
    func failsClosedOnScanLog() async {
        let gate = makeGate(scanLog: ScanLogStub(earlierEntry: .failure(StubError())))

        await #expect(throws: GateDecisionError.localDataUnavailable) {
            try await gate.decide(payload: "code", at: now)
        }
    }
}
