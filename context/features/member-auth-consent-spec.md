# Feature 7 — Member Auth & Consent

## Goal

Give PoloMember its shell and its front door: a member signs in with a phone number and a one-time code (mocked), then records POPIA consent of the current version before reaching the rest of the app. Collecting personal data (SA ID, plates, photo) is feature 8; withdrawing consent, export and account deletion are feature 13.

## App layout (PoloMember)

Mirrors PoloGuard (feature 5):

```
PoloMember/
  PoloMemberApp.swift           builds AppContainer → AppCoordinator
  ContentView.swift             root: switches on the coordinator's route
  App/                          AppContainer (composition root), AppCoordinator (routing)
  Presentation/SignIn/          PhoneEntryView, CodeEntryView, SignInViewModel (+ SignInError)
  Presentation/Consent/         ConsentView, ConsentViewModel
  Presentation/Home/            HomeView placeholder (sign-out; real tabs arrive with features 8–12)
PoloMemberTests/
  Mocks/                        closure/repository stubs, AsyncGate (as in PoloGuardTests)
  Presentation/                 SignIn/, Consent/ view model tests
```

## Composition and routing

- `AppContainer` wires `MockServer` (300 ms latency) → `HTTPAPIClient` + `AuthSession`, and the Keychain session store.
- `AppCoordinator.route`: `.signIn` | `.consent` | `.home`. On launch a session restored from the Keychain skips sign-in; the consent check decides between `.consent` and `.home`.
- Sign-out (Home toolbar, confirmation dialog) or a `.unauthorized` from any call ends the `AuthSession`, deletes the Keychain item and routes to sign-in.

## Session persistence (Keychain)

- Reuse `PoloData.KeychainValueStore<Value>`; `MemberSession` becomes `Codable`.
- Sign-in saves the full session; `AuthSession.onChange` keeps the rotated tokens in the Keychain (same as the guard).

## Sign-in (mock OTP)

Backend already exists: `PoloAPI.requestOTP(phone:)` and `verifyOTP(phone:code:)` → `MemberSession`; demo code `123456`; phones come from `members.json` (`+27820000001` Thandi, `+27820000002` James).

`SignInViewModel` with closure seams (`requestCode`, `verifyCode`, `onSignedIn`), as in the guard's sign-in:
- Step 1 — phone: normalised to `+27XXXXXXXXX` before sending; empty/invalid → inline validation, no request.
- Step 2 — code: 6 digits; "Change number" returns to step 1; "Resend code" calls `requestCode` again.
- A second tap while a request is running is ignored.
- Errors: `verifyOTP` 401 → `invalidCode` (the endpoint needs no token, so 401 only means wrong/expired code); `.offline` → `offline`; anything else → `unavailable`; `.cancelled` → back to idle.
- DEBUG shows the demo phones and the code.

## Consent (POPIA)

### Domain (PoloDomain)

- `ConsentPurpose` — enum of purposes (list: open question).
- `ConsentPolicy` — current `version` + purposes, each with `isRequired`, a title and a plain-language explanation of what is collected and why.
- `ConsentRecord` — `version`, `grantedPurposes: Set<ConsentPurpose>`, `recordedAt`.
- No repository protocol in the domain: view models take `throws(APIError)` closures (as in PoloGuard), wired by the coordinator to a concrete `PoloData.ConsentRepository` (`policy()`, `record()` — 404 → `nil`, `accept(_:version:)`).
- Rule: the member may proceed when a record exists, its version equals the policy version and every required purpose is granted.

### Mock server + API

- `GET /consent/policy` → current policy (no token: the text isn't personal data). Seeded from `Resources/consent-policy.json`; `bumpConsentPolicyVersion()` knob for tests and the DEBUG demo.
- `GET /members/me/consent` → the member's latest record, or 404 → "no consent yet".
- `PUT /members/me/consent` `{version, grantedPurposes}` → stores a record stamped by the server; rejects an outdated version (409), a missing required purpose (422) or an unknown purpose (400). `HTTPMethod` gained `.put`.
- Consent is stored in the server's in-memory state per member; DTOs + mapping in `PoloData`.

### Screen

- Policy text per purpose, toggles for optional purposes, required purposes shown as required; "Agree" enabled only when all required ones are on.
- A stale version (policy bumped) sends a signed-in member back through the screen.
- Declining required consent → explanation + sign-out option (the club can't issue a pass without it).

## Privacy

- Never log phone numbers, codes, tokens or consent contents.
- No personal data beyond the phone number is collected in this feature.

## Decisions (settled before `start`)

1. **Purposes:** `accessControl` (required — pass issuing and gate scan log); optional `vehiclePlates`, `photo`, `clubUpdates`. Feature 8 asks only for data whose purpose is granted.
2. **Offline launch:** the last accepted `ConsentRecord` is cached in the Keychain (`KeychainValueStore`, same as the session) and deleted on sign-out. Launch with a cached record of a valid shape goes straight to Home; when online, the policy version is re-checked and a stale version routes to consent.
3. **Phone input:** South Africa only — fixed `+27` prefix; accepts `082…`, `82…` or `+2782…` (spaces/dashes ignored), normalised to `+27XXXXXXXXX` (9 digits after the code).
4. **Home:** placeholder with sign-out only; real screens arrive with features 8–12.

## Tests (Swift Testing)

- `SignInViewModel`: step transitions, phone normalisation/validation, double-tap guard, error mapping (401/offline/other/cancelled), resend, change number.
- `ConsentViewModel`: required/optional toggles, agree enabled state, record sent with current version, errors.
- Consent rule (current version + required purposes) — pure domain tests.
- Consent DTO mapping with real wire JSON; mock server consent routes (404 before first consent, 409 stale version, 422 missing required).
- Coordinator routing only where it has logic (launch: restored session → consent check).

## Done when

- Fresh install: phone → code → consent → home; relaunch goes straight to home.
- Wrong code, offline and server errors show typed messages.
- Bumping the policy version in the mock server forces the consent screen again.
- `xcodebuild test` passes for PoloKit and both app schemes.

## Implementation notes (decided while building)

- Launch: restored session + cached consent → Home; restored session without it → Consent; no session → Sign-in. At Home the coordinator fetches only the **policy** and compares its version with the cached record. It does not fetch the server record, because the in-memory mock server forgets consents on relaunch (demo compromise, same as tokens). Offline or a server error keeps the cached consent.
- After sign-in the route is always Consent; the screen skips itself when the server already has a current record (e.g. after a sign-out on the same server run).
- Nothing is pre-ticked, required purposes included. A 409 on Agree reloads the policy, clears the choices and shows "notice updated". A 401 on load or Agree signs out.
- Sign-out deletes both Keychain items (session, consent).
- The DEBUG "Publish new privacy notice" menu on Home bumps the version, and that bump also resets on relaunch. So after accepting v2 and relaunching, the member is asked again for v1.

## Findings / follow-ups

- An **optional** typed-throws closure (`ConsentViewModel.Load?`) fails to compile for iOS 17: "runtime support for typed throws function types is only available in iOS 18". Non-optional typed-throws closures are fine; the test helper takes a non-optional default instead.
- Coordinator routing has no unit tests (no seam around `AppContainer`, same as PoloGuard). The rule it relies on (`ConsentPolicy.isSatisfied`) is tested; the flow goes to the feature 14 smoke test.
- The app didn't install on a device with free provisioning under `com.anton.chuiev.poloclub.*`. Like PoloGuard in feature 5, PoloMember and its test targets moved to `com.antonchuiev.poloclub.*`; the Keychain service string already matched.

