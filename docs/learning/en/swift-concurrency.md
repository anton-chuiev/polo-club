# Swift Concurrency (Swift 6)

## In one paragraph

Swift 6 language mode turns data-race safety into compile-time errors. Every value that crosses an isolation boundary must be `Sendable`, and every piece of mutable state must belong to exactly one isolation domain: an actor, the main actor, or a lock-protected value. PoloClub has several places where concurrency really matters:

- concurrent 401s that must trigger exactly one token refresh,
- a sync engine that can be started by a timer, a scan and a button all at once,
- a sign-out that can race a refresh already in flight.

So the project relies on actors, `Sendable` value types, a few locks and deterministic tests for the races.

## How PoloClub uses it

### Build settings: two different worlds

- **App targets**: `SWIFT_VERSION = 6.0`, `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` and `SWIFT_APPROACHABLE_CONCURRENCY = YES` (in `PoloClub.xcodeproj/project.pbxproj`).
  - Everything in an app is `@MainActor` unless it is marked otherwise. That's why view models are plain `@Observable final class` with no explicit `@MainActor` (`PoloGuard/Presentation/Gate/GateViewModel.swift:7`).
  - Approachable concurrency turns on `NonisolatedNonsendingByDefault`: a `nonisolated async` function runs on the caller's actor instead of hopping to the global executor.
- **PoloKit** (`Packages/PoloKit/Package.swift`): tools 6.2, so Swift 6 mode, but **no** default isolation and **no** `NonisolatedNonsendingByDefault`.
  - Library code is nonisolated by default.
  - A `nonisolated async` method (for example `EventRepository.refresh()`) continues on the global executor after an `await`, not on the main actor. This is exactly what caused the sign-out cache race (see below).
- Values that need to opt out in the app are marked explicitly: `nonisolated enum DeepLink` (`PoloMember/App/DeepLink.swift:5`) and `private nonisolated static func persist` (`PoloMember/App/AppContainer.swift:106`).

### Actors

| Actor | Why it's an actor | Where |
|---|---|---|
| `AuthSession` | Owns the tokens and the single in-flight refresh `Task` | `Packages/PoloKit/Sources/PoloData/AuthSession.swift:7` |
| `SyncEngine` | Owns the current run, the loop task, the failure counter and the subscribers | `Packages/PoloKit/Sources/PoloData/Sync/SyncEngine.swift:8` |
| `LocalStore` (`@ModelActor`) | Owns the SwiftData `ModelContext`, which isn't `Sendable` | `Packages/PoloKit/Sources/PoloData/Persistence/LocalStore.swift:7` |
| `MockServer` | The demo backend's mutable state (members, revocations, consents…) | `Packages/PoloKit/Sources/PoloMockServer/MockServer.swift:7` |

### Single-flight with a shared `Task`

`AuthSession.accessToken(replacing:refresh:)` (`AuthSession.swift:44`) works like this:

1. If the session no longer holds the rejected token, someone already refreshed it, so it returns the newer token (line 46).
2. Otherwise it reuses `refreshTask` or starts one (line 48). Every waiter `await`s the same `task.result`.
3. **Actor reentrancy.** After the `await`, the actor may have run other calls. So it re-checks the `generation` (line 53): if `end()`/`start()` ran meanwhile, the late result is discarded.
4. Only the first waiter to resume applies the result (`if refreshTask == task`, line 57).

`SyncEngine.syncNow()` (`SyncEngine.swift:55`) uses the same pattern. A caller that arrives during a run awaits `currentRun.value` instead of starting a second upload.

### `AsyncStream` fan-out

`SyncEngine.reports()` (`SyncEngine.swift:74`):

- Each subscriber gets its own stream from `AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))`.
- `onTermination` removes the subscriber, hopping back onto the actor with `Task { await self?.removeSubscriber(id) }`.
- `SyncStatusViewModel.run()` iterates the stream with `for await` inside a SwiftUI `.task`. When the view goes away, the task is cancelled, the stream terminates and the subscriber is removed (`PoloGuard/Presentation/Gate/SyncStatus/SyncStatusViewModel.swift:38`).

### Weak self in a long-running loop

`SyncEngine.start()` (`SyncEngine.swift:90`) holds the engine weakly inside its `Task`. An engine dropped without `stop()` is then released and the loop ends. This is tested (`SyncEngineTests` "A started engine dropped without stop is released").

### Locks where an actor would be wrong

- **`SessionFence`** (`Packages/PoloKit/Sources/PoloData/Persistence/SessionFence.swift:8`) is a `final class: Sendable` wrapping `OSAllocatedUnfairLock<Int>`.
  - "Is the session still the same?" and "write the cache" must be **one atomic step**. An actor can't do that if the write is synchronous code in the caller's context, and an `await` between the check and the write would reopen the race.
  - `save(ifStill:_:)` uses `withLockUnchecked`, because the closure touches the caller's non-`Sendable` cache store.
- **`DeviceKey`** (`Persistence/DeviceKey.swift:12`) creates the key under a lock. Two concurrent first refreshes would otherwise each create a key, and the credential bound to the overwritten key could never be shown.
- **`MockServerRegistry`** (`PoloMockServer/MockServerRegistry.swift:9`) is a lock-protected dictionary of handlers. `URLProtocol` instances are created by the system, so they need a global lookup.

### `@unchecked Sendable`, justified

- `MockURLProtocol` (`MockURLProtocol.swift:7`): the URL loading system calls `startLoading`/`stopLoading` on one thread.
- `CaptureSessionController` (`PoloGuard/Presentation/Gate/Scanner/CaptureScannerView.swift:65`): `AVCaptureSession` is configured once on main, then started and stopped only on a private serial queue (`startRunning()` blocks).

### `MainActor.assumeIsolated`

The AVFoundation metadata delegate is `nonisolated`, but it is registered on `.main`. So it calls `MainActor.assumeIsolated { onScan?(payload) }` (`CaptureScannerView.swift:59`) instead of spawning a `Task`, which would add a hop and reorder scans.

### Typed throws

Typed throws are used everywhere: `throws(APIError)`, `throws(PassError)`, `throws(GateDecisionError)`. They make `catch .unauthorized` exhaustive and cheap (`HTTPAPIClient.swift:23`).

## Decisions & trade-offs

- **Actors for state with async work** (`AuthSession`, `SyncEngine`, `LocalStore`); **locks for tiny synchronous critical sections** (`SessionFence`, `DeviceKey`, the registry). Making the fence an actor would force an `await` between the check and the write.
- **Single-flight by sharing a `Task`**, not with a boolean flag plus continuations. Every waiter gets the same `Result`, and cancelling one waiter doesn't cancel the refresh for the others.
- **Generation counters** (`AuthSession.generation`, `SessionFence`) instead of cancellation. A response that has already arrived can't be cancelled; it can only be ignored.
- **Inject time and sleep.** `SyncEngine` takes a `Clock` or a `sleep` closure plus `now`. `GateViewModel` takes `now` and `makeEventId`. This keeps tests deterministic.
- **The package doesn't adopt `NonisolatedNonsendingByDefault`.** We kept the library explicit. Its consequence (repository continuations run off the main actor) is handled by the fence instead of relying on executor inheritance.

## Gotchas we hit

1. **Sign-out cache race.**
   - `refresh()` in PoloKit resumes off the main actor, so its `cache.save` could land *after* the main-actor `signOut()` had cleared the caches. The result: the previous member's name and credential were left in the Keychain.
   - Cancelling `.task`s doesn't help, because the response has already been received.
   - Fixed with `SessionFence`: `signOut()` calls `endSession()` first (`PoloMember/App/AppCoordinator.swift:168`).
   - Reproduced deterministically by holding the stub on a `Gate`.
2. **`UNUserNotificationCenterDelegate` with `nonisolated async` methods crashed.**
   - UIKit calls the completion handler on whatever thread the async method finishes on, so a tap from the background crashed with "Call must be made on main thread".
   - Fixed by keeping the methods main-actor isolated (`PoloMember/App/AppDelegate.swift:5`).
3. **An optional typed-throws closure (`Load?`) doesn't compile for iOS 17**: "runtime support for typed throws function types is only available in iOS 18". Non-optional typed-throws closures are fine.
4. **Reentrancy in `AuthSession`.** Without the post-`await` generation check, a refresh that finished after sign-out would resurrect the session.

## Interview questions

1. **What does Swift 6 language mode change compared to Swift 5 with warnings?**
   Data-race diagnostics become errors. `Sendable` conformance, actor isolation and global-variable safety are enforced, so the code doesn't compile until every cross-isolation access is proven safe.

2. **What is actor reentrancy, and where does it bite in this project?**
   While an actor method is suspended at an `await`, the actor can run other messages. So any state you read before the `await` may be stale afterwards. `AuthSession` re-checks `generation` after awaiting the refresh task, and only the first resumer applies the result.

3. **How do you make sure N concurrent 401s cause one refresh?**
   Store the in-flight `Task<AuthTokens, Error>` on the actor. The first caller creates it and the others await the same task. Also compare tokens: if the session already holds a newer token than the one that was rejected, return it without refreshing at all.

4. **Why is `SessionFence` a lock and not an actor?**
   The check ("same session?") and the cache write must be atomic. With an actor, the caller would `await` the check and then write outside the actor, which leaves a gap where sign-out can slip in. A lock runs both in one critical section.

5. **What is `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, and why not use it in the package?**
   It makes unannotated declarations `@MainActor`. That is a good default for UI apps, because view models, coordinators and views are all main-thread code. A library like PoloKit does networking, crypto and storage that shouldn't be pinned to main, so it stays nonisolated and explicit.

6. **What does `NonisolatedNonsendingByDefault` change?**
   A `nonisolated async` function runs on the caller's executor instead of always hopping to the global concurrent executor. The apps have it through approachable concurrency; PoloKit doesn't. That difference is why a repository's `refresh()` continues off main.

7. **When is `@unchecked Sendable` acceptable?**
   When you can state the invariant that makes it safe and the compiler can't see it: a serial queue, a single-threaded system callback, or immutable-after-init. Write the invariant in a comment next to the conformance, as `MockURLProtocol` and `CaptureSessionController` do.

8. **`MainActor.assumeIsolated` vs `Task { @MainActor in }`?**
   `assumeIsolated` runs synchronously and traps if you're not actually on main. Use it when an API guarantees the main queue, like the AVFoundation delegate registered on `.main`. A `Task` adds an asynchronous hop and can reorder events.

9. **How does `AsyncStream` cleanup work for multiple subscribers?**
   Each subscriber gets its own continuation, stored in a dictionary on the actor. `onTermination`, triggered when the consumer's task is cancelled, schedules the subscriber's removal on the actor. `.bufferingNewest(1)` means a slow consumer sees only the latest report.

10. **Why does the sync loop capture `self` weakly?**
    A `Task` strongly retains what it captures. A loop that holds the engine strongly keeps it alive forever, even after its owner is gone. With `[weak self]`, `await self?.syncAndPlanNext` returns `nil` and the loop exits.

11. **How do you test a race deterministically?**
    Don't sleep. Hold the mocked dependency on a `Gate` (a continuation-based latch), perform the competing action (sign-out), then open the gate and assert on state. Or assert an invariant that holds under any interleaving: "each scan uploaded exactly once", "exactly one refresh request".

12. **What does typed throws give you, and what is its cost?**
    Exhaustive `catch` on a concrete error enum without casting, and better performance (no existential box). The cost is a runtime requirement for some forms: optional typed-throws function types need iOS 18. Error-type changes also ripple through signatures.

13. **Why do cancelled tasks still need generation checks?**
    Cancellation is cooperative and only observed at checkpoints. Once `URLSession` has returned the data, the code after the `await` runs anyway. Generation checks make late results harmless.

14. **What's wrong with `Task.detached` as a quick fix for main-thread work?**
    It drops priority, task-locals and isolation. It usually hides a design problem, namely work that should be `nonisolated` or live on a dedicated actor. PoloClub uses no detached tasks.
