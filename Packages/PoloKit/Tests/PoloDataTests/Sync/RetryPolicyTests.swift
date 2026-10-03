import PoloData
import Testing

struct RetryPolicyTests {
    let policy = RetryPolicy(initialDelay: .seconds(60), maxDelay: .seconds(600))

    @Test("The delay doubles with each consecutive failure")
    func delayDoubles() {
        #expect((1...4).map(policy.delay(afterFailures:)) == [.seconds(60), .seconds(120), .seconds(240), .seconds(480)])
    }

    @Test("The delay never exceeds the cap, however many failures")
    func delayIsCapped() {
        #expect(policy.delay(afterFailures: 5) == .seconds(600))
        #expect(policy.delay(afterFailures: 1_000) == .seconds(600))
    }
}
