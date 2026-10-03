# Current Feature: Guard Scanner

## Status

<!-- Not Started|In Progress|Completed -->

In Progress

## Goals

<!-- Goals & requirements -->

- **Composition root** in PoloGuard: `AppContainer` (`MockServer` → `HTTPAPIClient` + `AuthSession`, `PoloStore`, `SyncEngine`, `PassVerifier(ClubKeys.demoIssuerPublicKey)`), `AppCoordinator` routing sign-in ↔ gate; an `.unauthorized` sync outcome routes back to sign-in
- **Guard sign-in**: gate id + PIN → `PoloAPI.guardSession`; typed error states (wrong PIN, offline, server); session persisted in the Keychain and survives relaunch, so a guard who signed in once can keep scanning offline
- **Gate screen**: scanner on a real device — VisionKit `DataScannerViewController` (QR only) when `isSupported && isAvailable`, AVFoundation `AVCaptureMetadataOutput` fallback; camera permission denied → explanation + Settings link
- **Simulator "Simulate scan"** (DEBUG): pick a scenario — valid, screenshot (stale window), forged issuer, other device, revoked, expired — and feed a freshly generated payload through the same pipeline as a camera scan
- **Scan pipeline** (`GateViewModel`): payload → `PassVerifier.verify(_:at:revokedPassIds:)` with the locally cached revocation list → `ScanEvent` (new UUID, gate id, decision) → `ScanLogRepository.record` → `SyncEngine.syncNow()` fire-and-forget. Fully offline; the network never blocks a decision
- **Result screen**: full-screen ALLOW/DENY with `StatusChip`, pass kind + short pass id on ALLOW, human-readable `DenyReason` on DENY; large "Next scan" button; scanning pauses while a result is shown (no double scans)
- **Haptics**: success / error notification feedback for ALLOW / DENY (`.sensoryFeedback`)
- **Tests** (Swift Testing, `PoloGuardTests`): sign-in view model (success, wrong PIN, offline, in-flight guard), gate view model (allow/deny per reason, scan recorded with correct decision/gate id, sync triggered, scans ignored while a result is shown, revocation list honoured), simulate-scan payload generator produces the intended `DenyReason`
- Builds and tests green for PoloKit and both app schemes

## Notes

<!-- Any extra notes -->

- Builds on: `PassVerifier`, `PassPresenter` (domain-security), `PoloAPI.guardSession`, `AuthSession`, `MockServer` (networking), `PoloStore` / `SyncEngine` (offline-sync), `StatusChip`, `PoloButtonStyle(.large)`, `GlassCard` (design-system)
- Demo guard credentials come from `guards.json` (gate id + PIN); show them as a hint on the sign-in screen in DEBUG
- Simulate scan needs a member-side credential on the guard device: a DEBUG-only demo device key + a credential signed with `DemoIssuerKey` for a seeded pass (from `PoloMockServer`, never shipped in release logic). "Forged" = signed with a throwaway key; "other device" = device signature from a different key
- Domain → design mappings (`AccessDecision` / `DenyReason` → `StatusChip.Status` + copy) live in the guard app's Presentation layer
- Never log payloads, tokens or member names
- Out of scope (feature 6): scan log screen, sync banner, Offline toggle, manual plate/ID lookup
- Decisions:
  - Guard session (`AuthTokens` + gate id) persisted in the Keychain (`kSecClassGenericPassword`, `AfterFirstUnlockThisDeviceOnly`); cleared on sign-out / `.unauthorized`
  - Anti-passback deferred to feature 6 (it is a rule over the scan log)
  - ALLOW shows pass kind + short pass id (first 8 hex chars) — no member roster on the guard device
- Full spec goes to `context/features/guard-scanner-spec.md`

## History

<!-- Keep this updated. Earliest to latest. -->
<!-- Format per completed feature: date + name, one sentence of what shipped,
     then max 2–3 bullets for non-trivial decisions/gotchas worth remembering,
     then a `Details:` link to the spec. Full detail lives in the spec, not here.
     Minor milestones (setup, chore) get a single line, no bullets. -->

### 2026-10-03 — Project Setup — Completed
Xcode project (PoloMember, PoloGuard, PoloKit), Claude context/skills adapted from rick-verse without CI, Claude Design prompts, private GitHub repo.

### 2026-10-03 — Domain & Security — Completed
PoloKit split into `PoloDomain` + `PoloSecurity`; device-bound rotating pass tokens (club-signed credential + device signature per 30s window, `PC1.` wire format) verified fully offline by `PassVerifier`; CoreImage QR generation. 24 Swift Testing tests.
- Two signatures instead of TOTP: the guard holds only the club public key + revocation list, no member secrets; a screenshot dies in ~1 min, a copied credential fails on another device
- Signatures cover the exact received bytes (no JSON re-encode); unknown claims version → `unsupportedVersion`, not `malformed`
- Xcode project moved to repo root; package tests run from `Packages/PoloKit` (project-level PoloKit scheme has no test action)
- Details: `context/features/domain-security-spec.md`

### 2026-10-03 — Networking & Mock Server — Completed
`PoloData` networking (`APIClient` with typed `APIError`, `HTTPAPIClient`, `PoloAPI` endpoints, `package` DTOs) answered by an in-process `MockServer` actor through `MockURLProtocol`; 401-driven token refresh via a single-flight `AuthSession` actor. 46 new Swift Testing tests (70 total).
- 401 is the only expiry signal (no client-side `expiresAt`); concurrent 401s share one refresh; refresh tokens rotate; wrong role → 403 so it never triggers a refresh
- `MockURLProtocol` looks up a per-session handler by header — server or canned stub — so client unit tests don't depend on server logic; URLSession delivers bodies as `httpBodyStream`
- Demo tokens are readable so sessions survive relaunch of the in-memory server; consumed refresh tokens are forgotten on relaunch (demo compromise)
- Details: `context/features/networking-mock-server-spec.md`

### 2026-10-03 — Offline Sync — Completed
Guard-side offline store in `PoloData`: SwiftData scan log (pending scans are the outbox) and cached revocation list behind a `@ModelActor` `LocalStore`, exposed via `PoloStore` repositories; single-flight `SyncEngine` pulls revocations by cursor, then uploads scans in batches, with a periodic loop and backoff. 26 new Swift Testing tests (96 total).
- Revocations server-wins; a server cursor that went backwards (mock relaunch) triggers a full refetch that replaces the local list; upload `duplicates` count as synced
- `record` checks for an existing id instead of the `.unique` upsert, which would reset `syncedAt`; no per-record attempt count — backoff is per engine, from consecutive failed runs
- Loop holds the engine weakly; single-flight tested by invariant (each scan uploaded exactly once), loop timing by a `ManualSleeper`
- Details: `context/features/offline-sync-spec.md`

### 2026-10-03 — Design System — Completed
New dependency-free `PoloDesign` module: club palette tokens (light + dark), spacing/radius/tap-target/Dynamic Type font tokens, `GlassCard` (Liquid Glass on iOS 26, `.ultraThinMaterial` fallback), `PoloButtonStyle`, `StatusChip`, `PlateChip`, `Monogram`. No unit tests — no logic yet.
- No Claude Design exports existed → fallback club palette from the brief
- All text pairs meet WCAG AA: dark `primary` lifted to `#449874` with dark `onPrimary`; allow/amber chips use dark `onStatus`, only deny keeps white
- Domain → component mappings (e.g. `ScanDecision` → `StatusChip.Status`) belong to the feature that first needs them
- Details: `context/features/design-system-spec.md`
