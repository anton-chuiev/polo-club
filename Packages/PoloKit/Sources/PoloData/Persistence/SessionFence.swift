import os

/// The line sign-out draws under cached data. A refresh notes the generation before its request and caches the answer
/// only if no sign-out happened meanwhile — otherwise a response that arrives after sign-out cleared the caches would
/// write the previous member's data back.
///
/// One fence is shared by every repository of a signed-in session.
public final class SessionFence: Sendable {
    private let generation = OSAllocatedUnfairLock(initialState: 0)

    public init() {}

    /// Read before the request whose answer will be cached.
    public func current() -> Int {
        generation.withLock { $0 }
    }

    /// Runs `write` only if the session that read `generation` is still the current one. Checked and written under one
    /// lock, so `endSession()` can't slip in between. Returns whether `write` ran.
    @discardableResult
    public func save(ifStill generation: Int, _ write: () -> Void) -> Bool {
        // Unchecked: `write` touches the caller's cache store, which isn't `Sendable` state of this lock.
        self.generation.withLockUnchecked { current in
            guard current == generation else { return false }
            write()
            return true
        }
    }

    /// Sign-out: call before clearing the caches. A save that got in first is then removed by the clear; any later
    /// save is refused.
    public func endSession() {
        generation.withLock { $0 += 1 }
    }
}
