# Fix — Sign-out Cache Race

## Problem

A repository refresh that is in flight when the member signs out can write its cache **after** sign-out cleared it, so the data outlives the session.

Found in feature 10 (`EventRepository`), repeated in feature 11 (`AnnouncementRepository`). The one that matters is `PassRepository` (feature 9): its Keychain cache holds the member's name, tier and signed credential.

### Why it can happen

- `refresh()` is `async` on a `nonisolated` struct in PoloKit. The package doesn't enable `NonisolatedNonsendingByDefault`, so after `api.send` returns, the rest of `refresh()` — including `cache.save` — runs on the global executor, not the main actor.
- `AppCoordinator.signOut()` runs on the main actor: `await auth.end()`, then `passes.clear()`, `events.clear()`, `announcements.clear()`, then `route = .signIn`.
- SwiftUI cancels the tabs' `.task` refreshes only after the route change re-renders, and a request whose response already arrived is past any cancellation check. Unstructured refreshes (`notificationArrived()`) and pull-to-refresh aren't tied to the view at all.
- So: response arrives → sign-out clears → `cache.save` writes the old member's data.

### Consequence

- **Pass (personal data):** the next person to sign in on this device gets the previous member's pass from `cachedPass()` until the first refresh replaces it — name and tier on screen. The credential still verifies against the issuer key; only the QR fails, because the device key was deleted. A POPIA issue: personal data kept after the member asked to leave.
- **Schedule / announcements:** club-wide, not personal. A stale but harmless cache.

## Proposed fix (decision 1)

A **session fence** in PoloData that makes "check the session is still the same, then save" atomic with respect to sign-out.

```swift
/// Bumped on sign-out. A refresh notes the generation before its request and saves only if it's unchanged.
public final class SessionFence: Sendable {
    private let generation = OSAllocatedUnfairLock(initialState: 0)

    public func current() -> Int
    /// Saves under the lock only if no sign-out happened since `generation` was read; returns whether it saved.
    public func save(ifStill generation: Int, _ write: () throws -> Void) rethrows -> Bool
    /// Sign-out: every refresh started before this call is now stale.
    public func endSession()
}
```

- One shared fence per app (`AppContainer`), passed to `PassRepository`, `EventRepository` and `AnnouncementRepository`.
- `refresh()`: `let generation = fence.current()` before the request; `fence.save(ifStill: generation) { try cache.save(…) }` after it. A stale refresh still returns its value to the caller (its view model is being discarded anyway) but doesn't cache it.
- `PassRepository`'s 404 path (`cache.delete()`) needs no fence — deleting after sign-out is harmless.
- `AppCoordinator.signOut()` calls `fence.endSession()` **before** the clears. A save that won the lock before the bump is then removed by `clear()`; a save after the bump is dropped. No ordering left where data survives.
- `OSAllocatedUnfairLock` (iOS 16+) instead of `Mutex` (iOS 18+): the deployment target is iOS 17. Already used by `MockServerRegistry`.

### Alternatives considered

- **Cancel in-flight refreshes on sign-out.** The coordinator doesn't own the SwiftUI `.task`s, and cancellation can't stop a response that has already been received — it narrows the window, doesn't close it.
- **Make repositories `@MainActor`.** Saves and clears would be ordered on one actor, but sign-out awaits `auth.end()` before clearing, so a save could still land between the two; and it moves Keychain/file I/O onto the main actor.
- **Generation in `AuthSession` (actor).** The check and the save would have to happen inside the actor, so the repositories would hand it their cache writes — mixing auth and caching.

## Out of scope

- `PassRepository.loadOrCreateDeviceKey()` can create a device key after sign-out if a refresh *starts* then. The key isn't personal data and the next sign-in rebinds a credential to it — noted, not fixed.
- An old `UpdatesViewModel` kept alive by an unstructured `notificationArrived()` refresh after sign-out gets a 401 and calls `signOut()` again — idempotent, noted.
- Read flags / calendar flags / Wallet flags are written synchronously on the main actor, so they can't race with sign-out.

## Tests (Swift Testing, PoloDataTests)

- `SessionFence`: saves within the same session; refuses after `endSession()`; the write closure isn't called when refused.
- Per repository (`PassRepository`, `EventRepository`, `AnnouncementRepository`): the stubbed API call is held at a `Gate` (`Mocks/Barrier.swift`), the test ends the session and clears the repository, releases the call, and expects the cache to stay empty — the race reproduced deterministically, red before the fix.
- Existing refresh tests keep passing (same session → cached).

## Done when

- The three race tests fail on `main` and pass on the branch.
- `AppCoordinator.signOut()` ends the fence first; `AppContainer` shares one fence.
- `xcodebuild test` passes for PoloKit and both app schemes.

## Decisions (settled before `start`)

1. **Approach:** the session fence.
2. **Scope:** all three repositories, one shared fence.

## Implementation notes (decided while building)

- `SessionFence.save(ifStill:_:)` takes a non-throwing closure: every cache write is already best effort (`try?`). It uses `withLockUnchecked`, because `withLock` wants a `@Sendable` body and the write captures the repository's store. The lock is held only for the one write; contention exists only at sign-out.
- `PassRepository.refresh()` reads the generation first, before the device key and both requests, so a sign-out during either request drops the save.
- `fence` is a required `init` parameter (no default), so a repository can't be built with a private fence that sign-out never ends.
- `AppCoordinator.signOut()` ends the fence as its very first step, before `await auth.end()` — the earliest point, and in any case before the clears.
- The race tests hold the stubbed request on one `Gate` after it opened another (`started`), so the sign-out happens while the request is provably in flight. They failed on the unfenced code with the previous member's data in the cache (the pass test showed "Thandi Mokoena"), and pass with the fence.
