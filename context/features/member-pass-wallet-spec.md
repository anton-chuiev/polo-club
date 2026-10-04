# Feature 9 — Member Pass & Wallet

## Goal

Give the member the thing they open the app for: a digital pass card with a QR that rotates every 30 s and keeps working **offline**, plus an "Add to Apple Wallet" button behind a mocked `WalletService`. The QR is the one PoloGuard already verifies (feature 1 wire format `PC1.…`, feature 5 scanner), so this feature closes the loop member → gate.

Guest passes are feature 12; withdrawing consent / deleting the account is feature 13.

## What already exists

- `PassPresenter(deviceKey:window:)` → `qrPayload(for:at:)`, `RotationWindow.secondsRemaining(at:)`, `QRCodeGenerator` (PoloSecurity).
- `PoloAPI.credential(devicePublicKey:)` → `POST /passes/credential` → `SignedCredential` (PoloData + mock server).
- `PoloAPI.me` → `Member` (name, tier).
- `KeychainValueStore` / `SecureValueStore` (PoloData), already used for the session and the consent cache.

## Carry-over fix (mock server)

`/passes/credential` picks `passes.first(where: memberId && kind == .member)` and ignores revocations. It must skip revoked passes (the seed has a revoked pass for James). If every member pass is revoked → 404 `pass_not_found`. Covered by a mock server test.

## Device key

- One Curve25519 signing key per install, created on first need and stored in the Keychain (`KeychainValueStore`, raw representation, `AfterFirstUnlockThisDeviceOnly` — never migrates to another device, which is the point of device binding).
- Secure Enclave is not an option: it supports P-256 only, and the token format is Ed25519 (would need a `PC2` format — out of scope, noted for the interview).

## Credential lifecycle

- `PassRepository` (PoloData) — orchestrates device key + API + cache:
  - `cachedPass()` → the cached `SignedCredential` (Keychain), offline.
  - `refresh()` → `POST /passes/credential` with the device public key, caches the result; 404 `pass_not_found` → clears the cache and reports "no active pass".
- When to refresh: on first opening the pass screen with no cache, and on every appearance when online (picks up a revocation or a renewed pass). Offline or a server error keeps the cached credential.
- Sign-out deletes the cached credential, the cached member and the device key (decision 3).

## Reading the credential on the device

The card needs the pass validity and kind, but `CredentialClaims` is internal to PoloSecurity. Add a public way to read the `Pass` out of a credential **after checking the issuer signature** with `ClubKeys.demoIssuerPublicKey` (a tampered cache shows "pass unavailable", not wrong dates). Exact API decided at `start` (e.g. `PassVerifier.pass(in:)`).

## Pass screen (PoloMember)

`Presentation/Pass/` — `PassView`, `PassViewModel` (+ small subviews):

- Card (`GlassCard`): member name + `Monogram`, tier, validity ("Valid until 31 Dec 2027"), `StatusChip` for active / expired / not yet valid / unavailable.
- QR from `PassPresenter` + `QRCodeGenerator`, regenerated when the window changes; countdown ring from `RotationWindow.secondsRemaining`.
- Time is injected into the view model (`now: () -> Date`); the view drives ticks with `TimelineView(.periodic(…, by: 1))`, the view model only maps a date → state, so tests need no clock.
- Offline banner when the last refresh failed with `.offline` ("Your pass works offline").
- Screen brightness raised while the pass is visible (decision 4).
- States: loading (no cache, first fetch), ready, noActivePass (404), unavailable (no cache + error), with retry.

## Apple Wallet (mocked)

- `WalletService` protocol: `isAvailable`, `canAddPasses`, `addPass(for credential:) async throws(WalletError)`.
- Real path would be `PKAddPassesViewController` with a `.pkpass` signed by a Pass Type ID certificate — needs a paid account, so it isn't built.
- `MockWalletService`: fake success, see decision 2.
- The button follows Apple's guidelines: the system `PKAddPassButton` (wrapped in `UIViewRepresentable`; SwiftUI's `AddPassToWalletButton` takes real `PKPass` data, which we don't have).

## Navigation

`HomeView` placeholder → `MainTabView` with a single Pass tab (decision 1); the toolbar menu replaces the "Demo" button (decision 7).

## Privacy

- Never log the credential, QR payload, device key, member name or pass id.
- The member name is shown from `/members/me`; cached in the Keychain for offline (decision 5).
- `accessControl` consent is required to reach this screen already (feature 7) — no extra gate.

## Tests (Swift Testing)

- Mock server: credential skips revoked passes; 404 when only revoked passes.
- `PassRepository`: first refresh caches; offline keeps the cache; 404 clears it; device key created once and reused (fake `SecureValueStore`s, stubbed `APIClient` with real wire JSON).
- Credential reading: valid → `Pass`; tampered issuer signature → error.
- `PassViewModel`: state per date (QR changes across a window boundary, not within one; countdown; expired / not-yet-valid), offline banner, 404 → noActivePass, retry, cancellation.
- Round trip: a payload produced by the member's presenter is allowed by `PassVerifier` (already partly covered in PoloSecurity — add only if the app wiring adds something).
- `MockWalletService` only if it has logic.

## Done when

- Thandi signs in → pass card with a rotating QR; airplane mode → relaunch → the pass still shows and rotates.
- PoloGuard scanning the member's screen (two simulators / device) → ALLOW; revoke the pass on the mock server → the member sees "no active pass" after a refresh (the guard side can't see it — see Findings).
- James gets his non-revoked pass.
- Add to Wallet shows the mocked flow.
- `xcodebuild test` passes for PoloKit and both app schemes.

## Decisions (settled before `start`)

1. **Navigation:** Home becomes a `TabView` with one "Pass" tab now; Schedule / Updates tabs arrive with features 10–11. Each tab owns its `NavigationStack`.
2. **Mock Wallet:** a fake success. After "Add to Apple Wallet" the button is replaced by an "Added to Wallet" label (checkmark). The added state is kept per pass id in `UserDefaults` (not personal data: only a flag) and cleared on sign-out. `MockWalletService` is the only `WalletService`; the real `PKAddPassesViewController` path is described in a doc comment, not built.
3. **Sign-out** deletes the device key together with the session, consent, credential and cached member. The next sign-in creates a new key and the server binds a new credential.
4. **Brightness boost:** yes — raise to full while the pass screen is visible, restore the previous value on disappear and when the app goes to the background.
5. **Member offline:** `Member` (name, tier) is cached in the Keychain next to the credential, refreshed together with it, deleted on sign-out.
6. **DEBUG demo:** a "Revoke my pass" item (calls `MockServer.revoke(passId:)`, then refreshes the pass) so the revocation path is visible on one device.
7. **Toolbar menu instead of "Demo":** the text "Demo" button looks like a debug leftover. It is replaced by a standard iOS "more" menu — `ellipsis.circle`, accessibility label "More" — in the Pass tab's toolbar. Release items: "Sign out" (destructive, with the existing confirmation). DEBUG adds a "Demo" section below a divider: "Publish new privacy notice", "Revoke my pass". A recognisable system "more" icon avoids the problem that made us drop the bare icon in feature 7 (a custom symbol was easy to miss).

## Implementation notes (decided while building)

- Credential reading: `SignedCredential.pass(verifiedWith:) throws(CredentialReadError)` in PoloSecurity — issuer signature first, then the same claims checks as `PassVerifier` (malformed / unsupported version).
- `PassRepository` (PoloData) owns the device key, the credential call, `/members/me` and one Keychain cache item (`CacheEntry`: credential + member). `cachedPass()` re-verifies the cache on every read. `presenter()` never creates a key — a new one wouldn't match the cached credential; only `refresh()` creates it. Only a 404 from the credential call means "no active pass"; a 404 from `/members/me` is an ordinary error and keeps the cache. `MemberPass` (pass + member + credential) lives in PoloData because it carries a PoloSecurity type.
- `PassViewModel` takes closures (`refresh`, `makeCode`) plus `WalletService`; it signs and renders one QR per window **and** credential (cached outside observation), so the per-second `TimelineView` tick doesn't re-sign. The QR shows only while the pass is active; brightness is raised only while the QR is on screen (a visibility flag stops hidden tabs from raising it on a scene change).
- Offline or a server error keeps a cached pass; only `.offline` shows the notice. Without a cache, errors show a retry screen. `.unauthorized` signs out; `.cancelled` is ignored.
- `MoreMenu` (`ellipsis.circle`) lives in each tab's toolbar; `MemberMenuActions` carries sign-out and the DEBUG items. `HomeView` was renamed to `MainTabView`.
- Sign-out also clears the pass cache, the device key and the mock Wallet flags.

## Findings / follow-ups

- **Revocation doesn't reach the guard across apps.** PoloMember and PoloGuard each run their own in-process `MockServer`, so "Revoke my pass" in the member app never enters PoloGuard's revocation list — the guard keeps answering ALLOW after a sync. The "Done when" item "revoke → the guard denies after sync" can't be met in this architecture. Single-device revocation is shown instead: the member sees "No active pass", and the guard side is covered by its own seed (James's revoked pass) and tests. A shared backend (or a revoke knob in the guard's DEBUG menu) would be needed to demo it end to end.
- **Revocation is forgotten on relaunch.** The in-memory server restarts from the seed, so relaunching PoloMember restores a revoked pass — this is the way to reset the demo. There is no "Restore my pass" item (not in the spec).
- Checked by hand on the simulator: sign-in → rotating QR; airplane mode + relaunch keeps the pass; "Revoke my pass" → "No active pass"; Add to Wallet → "Added to Wallet"; PoloGuard scan → ALLOW.
