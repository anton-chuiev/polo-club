/// Exponential backoff for the periodic sync after consecutive failed runs.
public struct RetryPolicy: Hashable, Sendable {
    public let initialDelay: Duration
    public let maxDelay: Duration

    public init(initialDelay: Duration = .seconds(60), maxDelay: Duration = .seconds(600)) {
        self.initialDelay = initialDelay
        self.maxDelay = maxDelay
    }

    /// `initialDelay` after the first failure, doubling with each further one, never above `maxDelay`.
    public func delay(afterFailures failures: Int) -> Duration {
        guard failures > 0 else { return .zero }
        // Capping the exponent keeps the multiplier from overflowing; the cap below wins long before.
        let multiplier = 1 << min(failures - 1, 20)
        return min(initialDelay * multiplier, maxDelay)
    }
}
