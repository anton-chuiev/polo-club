# Testing: Swift Testing, Seams, Determinism, XCUITest

## In one paragraph

PoloClub tests **logic, not wiring**:

- view-model state transitions,
- DTO → domain mapping (with real wire JSON),
- repositories (especially where they absorb an API quirk),
- the sync engine,
- crypto,
- the mock server's routes.

Everything is mocked at a **protocol seam** (`APIClient`, `SecureValueStore`, repository protocols, closures), never at the network. Tests must be **deterministic**: no real network, no wall clock, no sleeping. Races are reproduced with continuation-based gates and barriers. Two XCUITest smoke flows cover what unit tests can't: app routing and a clean install.

Numbers: 240 PoloKit tests, plus unit tests for both apps' view models, plus 1 UI test per app.

## How PoloClub uses it

### Swift Testing

- Plain `struct` suites (implicit, no `@Suite` needed). A fresh instance per test gives isolated fixtures as stored properties (`let fence = SessionFence()`, `SessionFenceTests.swift:4`).
- `@Test("A behaviour in plain English")`, `#expect`, `#require`. Tests are named for **behaviour**, not methods. For example `"A refresh still in flight at sign-out doesn't write the member's pass back"` (`Packages/PoloKit/Tests/PoloDataTests/PassRepositoryTests.swift:200`).
- **Parameterised tests**:
  - `@Test("Codes one window apart are accepted…", arguments: [-30.0, 30.0])` (`PoloSecurityTests/PassVerifierTests.swift:28`);
  - deny reasons in `GateViewModelTests` (`PoloGuardTests/Presentation/Gate/GateViewModelTests.swift:73`).
- **Location**:
  - PoloKit tests in `Packages/PoloKit/Tests/<Module>Tests/`;
  - app tests in `<App>Tests/`, mirroring the layer-first structure;
  - shared mocks in `Mocks/`.

### Seams and doubles

- **`StubbedClient`** (`PoloDataTests/Mocks/StubbedClient.swift:15`): a real `HTTPAPIClient` over `MockURLProtocol.makeSession { request in … }`. The stub returns `MockResponse(status:json:)` with **real wire JSON**, so DTO decoding is exercised too. A `RequestRecorder` actor records requests for assertions (path, headers, body).
- **Wire fixtures as code**, e.g. `SyncWire.revocations(_:cursor:)` and `SyncWire.uploadResult` (`Mocks/SyncFixtures.swift:24`).
- **In-memory stores**: `InMemoryValueStore` for `SecureValueStore`/`ValueStore`; `PoloStore(inMemory: true)` with a unique configuration name per test.
- **App fakes**: `FakeWalletService`, `FakeCalendarService`, `FakeNotificationAuthorizer`, `GateMocks`. View models take closures, so most tests pass lambdas.
- **Injected time and ids**: `now:` and `makeEventId:` on `GateViewModel`, `now:` on `MockServer` and `SyncEngine`, `at: Date` in the verifier.

### Determinism tools

| Tool | What it does | Where |
|---|---|---|
| `Gate` / `AsyncGate` actor | Parks callers until `open()`. Holds a mocked call in flight while the test does something else (e.g. sign-out) | `PoloDataTests/Mocks/Barrier.swift:22`, `PoloMemberTests/Mocks/AsyncGate.swift:2` |
| `Barrier` actor | Releases N arrivals together. Used to make 5 requests hit 401 at the same time | `Barrier.swift:2` |
| `ManualSleeper` actor | Records requested sleep durations and parks until `advance()`. Drives the sync loop and checks backoff without real time | `Mocks/SyncFixtures.swift:52` |
| Invariant assertions | "Exactly one refresh request", "each scan uploaded exactly once": true under any interleaving | `TokenRefreshTests.swift:38`, `SyncEngineTests.swift:174` |

Example: concurrent 401s share one refresh (`TokenRefreshTests.swift:38`):

1. 5 tasks call `send(PoloAPI.me)`.
2. The stub holds stale-token requests on a `Barrier(count: 5)`, then returns 401 for all of them.
3. The test expects 5 successful results, **exactly 1** `/auth/refresh` request, and 5 retries with the new token.

Example: the sign-out race. The stub signals that it has started, then waits on a `Gate`. The test signs out, opens the gate, and expects the cache to be empty. This test was red on the old code ("Thandi Mokoena" left in the pass cache) and green with `SessionFence`.

### Server tests

`PoloMockServerTests` call `MockServer.handle(MockRequest)` directly, without `URLProtocol`, for routes, auth (401 vs 403), idempotent uploads, consent rules and sponsorship limits. One integration test runs the full chain `HTTPAPIClient → URLSession → MockURLProtocol → MockServer`, to catch wiring mistakes.

### Hosted vs unhosted

Keychain tests live in the app test target. Unhosted SPM tests get `-34018` (no entitlement) (`PoloGuardTests/Keychain/KeychainValueStoreTests.swift:5`).

### UI tests (XCUITest)

- XCUITest has no Swift Testing support, so these targets stay on **XCTest** (`PoloMemberUITests/PoloMemberUITests.swift:4`).
- `app.launchArguments = ["-uiTesting"]` → `UITestLaunch.eraseAppData()` in DEBUG: Keychain, Application Support, tmp and `UserDefaults` are erased, and mock latency is set to zero (`Packages/PoloKit/Sources/PoloData/Persistence/UITestLaunch.swift`).
- Flows:
  - guard: sign in → Demo → valid pass → ALLOWED → scan log row → sign out;
  - member: OTP → consent (required only, which avoids the notification alert) → Pass QR → every tab → sign out.
- Selectors are `accessibilityIdentifier`s named `<screen>.<element>` (`signIn.phone`, `consent.agree`, `pass.qr`, `more.signOut`).
- Run on iOS 26.2 and iOS 18.6 simulators.

### What is deliberately not tested

SwiftUI views, design tokens, pass-through use cases, and coordinators without a seam (covered by the UI smoke flows). A test that only restates a constant is noise.

## Decisions & trade-offs

- **Mock the `APIClient` seam with real JSON**, not hand-built DTOs. It catches wire mismatches.
- **Canned stubs for client tests, the real mock server for integration.** Client tests don't break when server logic changes.
- **Invariant-based concurrency tests** instead of forcing one specific interleaving. They are robust and still meaningful.
- **"A test that resists being written cleanly is a finding about the production code."** We report it rather than contort the test. Example: `AppCoordinator` has no seam around `AppContainer`, so it was left to the UI tests.

## Gotchas we hit

- An optional typed-throws closure in a test helper didn't compile for iOS 17. The helper takes a non-optional default.
- A `.combine`d accessibility element isn't an `otherElement`. Query it with `descendants(matching: .any)`.
- A confirmation dialog repeats its trigger's label. Match the confirm button by label **and** a different identifier (`PoloMemberUITests.swift:36`).
- SwiftUI `Toggle` in XCUITest: a tap on the row's centre lands on the label. Tap the inner switch.
- Parallel in-memory SwiftData stores collided until each got a unique name.

## Interview questions

1. **Swift Testing vs XCTest: what's different?**
   - Macros (`@Test`, `#expect`, `#require`) instead of `XCTAssert*` and the `test` prefix.
   - Parameterised tests with `arguments:`.
   - Traits (tags, `.enabled(if:)`, time limits).
   - Suites as structs, with a fresh instance per test.
   - Parallel by default.
   - Better failure messages, because `#expect` captures sub-expressions.
   XCUITest and performance tests still need XCTest.

2. **What do you unit-test in an MVVM app?**
   View-model state transitions and side effects (calls recorded on fakes), error mapping, race guards, cancellation vs error. Also mapping and repositories. Not views or pass-through code.

3. **Where do you put the mock: network, client, or repository?**
   At the closest stable protocol seam to the code under test. View models: closures or repository protocols. Repositories: the `APIClient` protocol, ideally a real client over a stubbed `URLProtocol` with real JSON.

4. **How do you test async code without `sleep`?**
   Inject clocks and sleepers, use continuation-based gates and barriers to control ordering, and await completion signals. Assert on state after awaiting, not after a delay.

5. **How do you test that concurrent requests trigger exactly one refresh?**
   Fire N tasks. Hold the stale requests on a barrier until all are in flight, then reject them together. Assert exactly one refresh request and N successes. The invariant holds under any interleaving.

6. **How do you reproduce a race condition deterministically?**
   Make the slow operation wait on a gate, after it signals that it started. Perform the competing operation, open the gate, and assert the outcome. Write it first so it's red on the buggy code.

7. **Why use real wire JSON in tests?**
   It exercises the `Codable` keys, date formats and optionality exactly as in production. Hand-built DTOs bypass decoding and can hide mismatches.

8. **Why do Keychain tests fail in SPM test bundles?**
   No host app, so no entitlements or Keychain access group. The result is `errSecMissingEntitlement` (-34018). Run them in a hosted app test target.

9. **How do you make UI tests reliable?**
   - Clean state on every launch (a launch argument that wipes data).
   - Zero artificial latency.
   - Accessibility identifiers instead of labels.
   - `waitForExistence` with timeouts.
   - Avoid system alerts in the flow, and keep UI tests as few, high-value smoke flows.

10. **What coverage target do you aim for, and for what?**
    About 80% on business logic (domain, data, view models). Coverage of views or generated code isn't meaningful. Coverage is a signal, not the goal.

11. **What are parameterised tests good for here?**
    The same rule with many inputs: deny reasons, skew windows, invalid payloads, phone-number formats. Each argument is reported as its own case.

12. **How do you test a periodic loop with backoff?**
    Inject the sleep function (`ManualSleeper`). Fail runs through the stub, then assert the requested delays (60, 120, …) and the return to the interval after a success, advancing manually.

13. **What do you do when a class is hard to test?**
    Treat it as a design signal: missing seam, too many responsibilities, hidden dependencies. Propose a seam (protocol or closure) instead of testing private internals or adding sleeps.
