# Feature 5 — Guard Scanner

## Goal

Make PoloGuard usable at a gate: a guard signs in once, then scans passes and gets an ALLOW/DENY verdict that never waits on the network. Every scan goes into the local log (the outbox from feature 3), and the sync engine is nudged after each one. The scan log screen, sync banner, Offline toggle, manual lookup and anti-passback are feature 6.

## App layout (PoloGuard)

```
PoloGuard/
  PoloGuardApp.swift            builds AppContainer → AppCoordinator
  ContentView.swift             root: switches on the coordinator's route
  App/                          AppContainer (composition root), AppCoordinator (routing)
  Presentation/SignIn/          SignInView, SignInViewModel (+ SignInError)
  Presentation/Gate/            GateView, GateViewModel, ScanResultView, ScanResultContent, SimulateScanMenu
  Presentation/Gate/Scanner/    QRScannerView, DataScannerView, CaptureScannerView
PoloGuardTests/
  Mocks/                        ScanLogSpy, RevocationStub, CallCounter, AsyncGate, Demo ids
  Presentation/                 SignIn/, Gate/ view model + content tests
  Keychain/                     KeychainValueStore tests
```

## Composition and routing

- `AppContainer` wires `MockServer` (300 ms latency) → `HTTPAPIClient` + `AuthSession`, `PoloStore` (on disk), `SyncEngine`, `PassVerifier(ClubKeys.demoIssuerPublicKey)`, the Keychain session store and, in DEBUG, `DemoScanGenerator`.
- `AppCoordinator.route`: `.signIn` | `.gate(gateId:)`. On launch a session restored from the Keychain goes straight to the gate, so a guard can keep scanning offline after a restart.
- `routeDidChange()` (driven by `.task(id: route)`) starts the periodic sync loop at the gate and stops it at sign-in.
- Sign-out (toolbar, behind a confirmation dialog: signing in again needs the network, so an accidental tap offline would stop the gate), or a sync that comes back `.failed(.unauthorized)` after a scan, ends the `AuthSession`, deletes the Keychain item and routes to sign-in.

## Session persistence (Keychain)

- `PoloData.KeychainValueStore<Value: Codable>` behind the `SecureValueStore<Value>` protocol: a generic-password item holding JSON, with `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`. Save is update-then-add; deleting a missing item isn't an error; typed `KeychainError`.
- `GuardSession` is now `Codable`.
- `AuthSession` gained an optional `onChange` handler. It fires on every real change of `tokens`: start, end, a rotated pair and a rejected refresh. The container uses it to keep the Keychain copy current, so a refresh's new refresh token survives a relaunch. Sign-in saves the full session (with its gate) first, and `onChange` only swaps the tokens.

## Sign-in

`SignInViewModel(authenticate:onSignedIn:)` uses a closure seam that the coordinator wires to `PoloAPI.guardSession`.
- The gate id is trimmed and lowercased; both fields are required; a second tap while signing in is ignored.
- Errors: 401 → `invalidCredentials` (the endpoint needs no token, so a 401 can only mean a wrong gate or PIN); `.offline` → `offline`; anything else → `unavailable`; `.cancelled` → back to idle.
- DEBUG shows the demo gate/PIN pairs.

## Scan pipeline (`GateViewModel`)

`handleScan(payload)`:
1. Ignored unless the state is `.scanning`. This prevents double scans while a result is shown or a scan is being verified.
2. Read the cached revocation list. If that fails → `.revocationListUnavailable` (**fail closed**: no decision, nothing logged).
3. `PassVerifier.verify(payload, at: now(), revokedPassIds:)`.
4. Build a `ScanEvent` (injected id + clock, gate id, `ScanDecision(decision)`; `passId` only for an allow) → `ScanLogRepository.record`.
5. State becomes `.decided(decision, isLogged:)`, and the result is on screen from this point.
6. If the scan was logged: `await sync()`; on `.failed(.unauthorized)` → `onUnauthorized()`.

`nextScan()` returns to `.scanning`. `handleScan` returns after the follow-up sync, so tests await it deterministically while the UI calls it in a `Task`.

## Scanner

- `QRScannerView` requests camera access when it's not determined. Then:
  - no camera (simulator) → "Use Simulate scan";
  - denied/restricted → explanation plus an Open Settings button;
  - authorized → VisionKit `DataScannerViewController` (QR only) when `isSupported && isAvailable`, otherwise the AVFoundation `AVCaptureMetadataOutput` fallback.
- Both scanners stop while `isActive` is false.
- `CaptureSessionController` (`@unchecked Sendable`, documented) configures the session once and starts/stops it on its own serial queue, because `startRunning()` blocks.
- `NSCameraUsageDescription` is set through `INFOPLIST_KEY_` build settings.

## Simulate scan (DEBUG)

`PoloMockServer.DemoScanGenerator` builds a real payload for each scenario, signed with the demo issuer key and presented by a fresh device key:

| Scenario | How | Verdict |
|---|---|---|
| valid | seeded member pass | ALLOW |
| screenshot | presented 3 windows ago | `staleCode` |
| forgedIssuer | credential signed by a throwaway key | `invalidIssuerSignature` |
| otherDevice | device signature from a different key | `invalidDeviceSignature` |
| revoked | seeded revoked pass | `revoked` (after the first revocation pull) |
| expired | pass that lapsed yesterday | `expired` |

The payload goes into the same `handleScan` as a camera scan.

Mock server seed: `passes.json` gained a third pass (James's old card) with `"revoked": true`. `MockSeed.revokedPassIds` feeds the server's revocation list at start (cursor 1). `/passes/credential` still picks the member's first pass (James's active one comes first); skipping revoked passes there is left to feature 9.

## Result screen

- Top half: status color (allow green with dark text, deny red with white text), a large icon and ALLOWED/DENIED.
- Bottom half: `StatusChip`, then a headline: "Member pass · A1B2C3D4" (kind plus the first block of the pass id; no member roster on the guard device) or the deny reason's title. Below that: detail copy, a "Not saved to the scan log" warning when the record failed, and a large "Next scan" button.
- Haptics: `.sensoryFeedback` → `.success` for ALLOW, `.error` for DENY or an unavailable revocation list.
- The domain → copy/component mapping lives in `ScanResultContent`, in the app's Presentation layer.

## Tests (Swift Testing)

- **PoloKit (+6, 102 total):**
  - `DemoScanGenerator`: each scenario gives its intended verdict; the revoked scenario passes without a synced list.
  - The seeded revocation is served at cursor 1.
  - `AuthSession.onChange` reports changes (not no-ops) and reports a rejected refresh as an end.
- **PoloGuardTests (23 test functions):**
  - `GateViewModel`:
    - allow is recorded with gate, time and id;
    - each deny reason is shown and recorded;
    - revocation list is honoured;
    - one sync per scan;
    - scans are ignored while a result is shown;
    - unreadable revocations fail closed;
    - a failed record is flagged and not synced;
    - unauthorized signs out, while offline or 5xx doesn't.
  - `SignInViewModel`: success, error mapping, cancellation, required fields, in-flight tap ignored.
  - `ScanResultContent`: headline per pass kind, log warning only for an unlogged decision (not for an unavailable revocation list), no content while scanning.
  - `KeychainValueStore`: round-trip, replace, idempotent delete. These live in the app test target because unhosted SPM tests have no Keychain entitlement (`-34018`).

## Findings / follow-ups

- `AccessDecision.deny` carries no pass id, so denied scans (even revoked or expired, where the credential is genuine) are logged with `passId: nil`. Feature 6's log and anti-passback may want the verifier to return the pass id with the reason for denies that pass the issuer check.
- The periodic sync loop doesn't report results, so an `.unauthorized` from a timer run surfaces only on the next scan.
- `AppCoordinator` has no unit tests: routing depends on the concrete container (Keychain, store). It would need a seam to test.

## Device verification

- Checked by hand on an iPhone XR (iOS 18.7, material fallback, free provisioning): sign-in, camera permission, VisionKit scanning and all six scenarios. The codes came from a throwaway Mac tool (outside the repo) that shows a live `DemoScanGenerator` QR.
- Free provisioning couldn't register `com.anton.chuiev.poloclub.pologuard`, so PoloGuard's bundle ids are now `com.antonchuiev.poloclub.*`, and the Keychain service string matches. PoloMember will need the same change before it goes on a device.
