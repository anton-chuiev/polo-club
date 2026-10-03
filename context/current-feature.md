# Current Feature: Guard Log & Sync

## Status

<!-- Not Started|In Progress|Completed -->

In Progress

## Goals

<!-- Goals & requirements -->

- **Scan log screen** in PoloGuard: recent scans (time, gate, ALLOW/DENY + reason, short pass id) with a pending/synced state per entry, from `ScanLogRepository`
- **Sync banner** at the gate: last sync outcome (synced / offline / pending count / failed), driven by `SyncReport`s
- **Offline toggle** (guard-side demo switch) that puts the mock server/client offline, so the offline path can be shown live: scans keep working, log fills with pending, sync catches up when toggled back
- **Anti-passback**: a pass that was already allowed at the gate is denied on a repeat entry within a window, decided offline from the local log
- **Carry-over from feature 5:**
  - `PassVerifier` returns the pass id on denies past the issuer check (revoked / expired / stale / wrong device), so denied scans are logged with it
  - `SyncEngine` publishes run reports (`AsyncStream<SyncReport>`) — feeds the banner
  - Coordinator signs out when a timer-run sync comes back `.unauthorized`
- Unit tests (Swift Testing) for the new logic: verifier pass id on denies, report stream, anti-passback rule, log/banner view models

## Notes

<!-- Any extra notes -->

- Source: backlog row #6 (`context/features/backlog.md`); no separate spec yet — write `context/features/guard-log-sync-spec.md` during implementation, as for previous features
- Offline scanning stays the critical requirement: nothing new may make a gate decision wait on the network
- **Open questions (decide at `start`):**
  - ~~Manual lookup~~ → **dropped from the MVP:** not in the brief, online-only so it adds nothing to the offline story, and it pulled in a SwiftData schema migration. Moved to the backlog's "After the MVP" section with the design and the migration findings
  - ~~Anti-passback shape~~ → **decided:** hard deny `DenyReason.alreadyEntered` (entry-only scanning, no in/out state); only ALLOWED scans count; window injected, default 10 min; result screen shows when/where the pass already entered. Decided offline from the local log → per device only (other gates' scans aren't pulled — documented limitation). New `GateDecision` use case (verifier + revocations + log) in `PoloDomain` behind a `PassVerifying` protocol; `ScanLogRepository.lastAllowedScan(passId:after:)`. Out of scope: guard override, exit scanning
  - ~~Offline toggle scope~~ → **decided:** flips `MockServer.setOffline` (the real `URLError` → `APIError.offline` → `SyncReport.offline` path, no client-side fake). DEBUG-only, in one "Demo" menu with Simulate scan. Every toggle triggers `syncNow()` so the banner (driven by the last `SyncReport`, not the toggle) updates at once and pending scans catch up without waiting for backoff. Not persisted (in-memory server starts online). Airplane mode has no effect on the in-process mock — not mirrored via `NWPathMonitor`
- Denied scans before the verifier change keep `passId: nil` — no migration needed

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

### 2026-10-03 — Guard Scanner — Completed
PoloGuard can now be used at a gate: guard sign-in with the session kept in the Keychain, VisionKit scanning (AVFoundation fallback), offline `PassVerifier` decision → local scan log → `syncNow`, and a full-screen ALLOW/DENY with haptics. DEBUG "Simulate scan" uses `DemoScanGenerator`. 6 new PoloKit tests (102 total) + 23 PoloGuard test functions.
- Fails closed when the cached revocation list is unreadable. Denied scans are logged without a pass id (verifier limitation, carried over to feature 6). `AuthSession.onChange` keeps rotated tokens in the Keychain
- Keychain tests live in the app test target: unhosted SPM tests get `-34018`
- Free provisioning needed the bundle id moved to `com.antonchuiev.poloclub.*`. All scenarios verified on an iPhone XR (iOS 18.7) against a throwaway Mac QR tool (backlog #16)
- Details: `context/features/guard-scanner-spec.md`
