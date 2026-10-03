import Foundation

/// Splits time into fixed-length windows; a pass code is only valid for the window it was signed in (± skew).
public struct RotationWindow: Hashable, Sendable {
    public let length: TimeInterval

    public init(length: TimeInterval = 30) {
        precondition(length > 0, "Rotation window length must be positive")
        self.length = length
    }

    /// `floor(unixTime / length)`; dates before 1970 clamp to 0.
    public func index(at date: Date) -> UInt64 {
        UInt64(max(0, date.timeIntervalSince1970) / length)
    }

    /// Time left until the next rotation, in `(0, length]`. Drives the countdown in the UI.
    public func secondsRemaining(at date: Date) -> TimeInterval {
        length - max(0, date.timeIntervalSince1970).truncatingRemainder(dividingBy: length)
    }
}
