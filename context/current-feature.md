# Current Feature: Learning Docs

## Status

<!-- Not Started|In Progress|Completed -->

In Progress

## Goals

<!-- Goals & requirements -->

- `docs/learning/en/` and `docs/learning/ru/` (same files, English and Russian) get one Markdown file per technology used in the project, written for interview prep: what it is, how PoloClub uses it (with `file:line` references to the real code), the decisions/trade-offs taken and gotchas found during the build
- Each file ends with 10–15 interview questions + concise answers (basic → senior), anchored to this codebase where possible
- `docs/learning/README.md` links both languages; `en/README.md` and `ru/README.md` — index of topics with a one-line hook each, plus a short "project pitch" walkthrough (architecture in 2 minutes)
- Proposed topics (one file each):
  - `swift-concurrency` — Swift 6 strict concurrency, actors, `Sendable`, `@MainActor`, single-flight (`AuthSession`, `SyncEngine`), `SessionFence`, `NonisolatedNonsendingByDefault`
  - `swiftui-architecture` — Clean Architecture + MVVM + Coordinator, `@Observable`, `@Environment` DI, `NavigationStack` routing, `HomeRouter`, Liquid Glass with fallback
  - `spm-modularization` — PoloKit modules, dependency direction, `public`/`package`/`internal` access
  - `cryptokit-pass-tokens` — Ed25519, club-signed credential + device signature, 30 s rotation, clock skew, `PC1.` format, offline `PassVerifier`
  - `qr-scanning` — CoreImage QR generation, VisionKit `DataScannerViewController`, AVFoundation fallback
  - `networking-mock-server` — `APIClient`, typed `APIError`, `MockURLProtocol` + `MockServer` actor, 401-driven refresh
  - `swiftdata-offline-sync` — `@ModelActor`, outbox, idempotency, `SyncEngine`, conflict resolution, migration traps
  - `keychain-secure-storage` — Keychain items, `ThisDeviceOnly`, device key, why not Secure Enclave
  - `passkit-wallet`, `eventkit-calendar`, `push-deep-links` — mocked Wallet, `EKEventEditViewController` without permission, `simctl push`, `poloclub://`, main-actor notification delegate
  - `popia-privacy` — consent versioning, withdrawal vs deletion, export, no personal data in logs
  - `testing` — Swift Testing, protocol-seam mocks, determinism (`Gate`, `ManualSleeper`), XCUITest with `-uiTesting`
- Every code reference verified against the current `main`; Apple API claims checked with Apple docs MCP / Context7
- Docs only — no source code changes; no unit tests needed (nothing to test)

## Notes

<!-- Any extra notes -->

- Source: backlog #15 (`learning-docs` — "`docs/learning/*.md` per technology + interview questions"). Spec: `context/features/learning-docs-spec.md`
- Material per topic comes from the code plus the feature specs in `context/features/*-spec.md` and the History bullets (decisions and gotchas already documented there)
- Purpose: StartupSoft short-term iOS role interview — the docs should let the author explain and defend every choice in the project
- Decided at `start`: topic list as above; two copies — English and Russian (code identifiers, file paths and API names stay in English in the Russian copy); 10–15 questions per file
- `pass-qr-tool` (#16) is still after this in the backlog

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

### 2026-10-03 — Guard Log & Sync — Completed
PoloGuard shows the offline path: scan log with pending/synced state, a sync banner fed by `SyncEngine.reports()`, a DEBUG "Server offline" toggle, and anti-passback (`alreadyEntered` within 10 min) decided from the local log by a new `GateDecision` use case in `PoloDomain`. 10 new PoloKit tests (112 total) + 39 PoloGuard test functions.
- Genuine denials (past the issuer signature) now carry the pass, so they're logged with its id; unreadable revocations or scan log fail closed. `.unauthorized` from any sync run signs out via `SyncStatusViewModel`
- Manual plate/ID lookup dropped from the MVP (not in the brief, online-only, needed a SwiftData migration) → backlog "After the MVP", with two migration traps found by tests: Codable-enum attributes aren't filled by lightweight migration, and a model class shared by two schema versions breaks one of them
- Anti-passback is per device (other gates' scans aren't pulled). Flow checked by hand in the simulator
- Details: `context/features/guard-log-sync-spec.md`

### 2026-10-03 — Member Auth & Consent — Completed
PoloMember gets its shell and front door: two-step mock OTP sign-in (SA numbers normalised to `+27…`), session and last accepted consent kept in the Keychain, and a versioned POPIA consent screen (required `accessControl`, optional plates/photo/club updates, nothing pre-ticked) backed by new `ConsentRepository` + mock server consent routes. 19 new PoloKit tests (131 total) + 23 PoloMember test functions.
- Launch with a cached consent goes straight to Home; online, only the policy version is re-checked (the in-memory server forgets consents on relaunch). A 409 on Agree reloads the new policy and clears the choices
- An optional typed-throws closure needs the iOS 18 runtime, so it won't compile for iOS 17; non-optional ones are fine
- PoloMember bundle ids moved to `com.antonchuiev.poloclub.*` for free provisioning; flow verified on an iPhone XR
- Details: `context/features/member-auth-consent-spec.md`

### 2026-10-04 — Member Pass & Wallet — Completed
PoloMember gets a Pass tab: card with a QR rotating every 30 s (countdown ring, full brightness), working offline from a Keychain-cached device key + credential + member, and "Add to Apple Wallet" behind a mocked `WalletService`. PoloKit: `SignedCredential.pass(verifiedWith:)`, `PassRepository`, `/passes/credential` skips revoked passes. 18 new PoloKit tests (149 total) + 21 PoloMember test functions.
- Device key lives in the Keychain (`ThisDeviceOnly`): Secure Enclave is P-256 only, tokens are Ed25519. Only the credential call's 404 means "no active pass"; offline or server errors keep the cached pass
- Home → `TabView`; the "Demo" button → `ellipsis.circle` "More" menu (sign-out + DEBUG "Revoke my pass"). Sign-out also clears pass, device key and Wallet flags
- Each app runs its own in-process mock server, so a member-side revoke never reaches PoloGuard; relaunching restores the pass. Flow checked by hand in the simulator
- Details: `context/features/member-pass-wallet-spec.md`

### 2026-10-04 — Member Schedule & Calendar — Completed
PoloMember gets a Schedule tab: upcoming matches and social events grouped by club day or in a `UICalendarView` month, cached offline, with "Add to Calendar" through the system `EKEventEditViewController`. PoloKit: `ClubEvent`, `GET /events` with a day-offset `events.json`, `FileValueStore` + `EventRepository`. 16 new PoloKit tests (165 total) + 20 PoloMember test functions.
- `EKEventEditViewController` needs no calendar permission since iOS 17 (out of process): no usage string, no prompt; the app only learns saved vs cancelled, so "Added" is a local flag. Times and grouping use the club time zone `Africa/Johannesburg`
- Non-personal cache goes to a JSON file (`ValueStore`), not the Keychain or SwiftData; ended events are filtered when read, so a stale offline cache never shows them
- Found: sign-out during a refresh can re-write a cache — harmless for the schedule, but `PassRepository` has the same race with personal data (follow-up fix). Flow checked by hand in the simulator
- Details: `context/features/member-schedule-spec.md`

### 2026-10-05 — Member Updates, Push & Deep Links — Completed
PoloMember gets an Updates tab (pinned urgent notice first, category tags, unread dots + tab badge, detail with the related event and Add to Calendar, cached offline), push via `xcrun simctl push` with `.apns` fixtures in `Tools/push/`, and `poloclub://` deep links from URLs and notification taps. PoloKit: `Announcement`, `GET /announcements` with a minutes-ago `announcements.json`, `AnnouncementRepository`. 14 new PoloKit tests (179 total) + 30 PoloMember test functions.
- Notification permission is asked only with the `clubUpdates` consent; no APNs registration. `HomeRouter` holds the tab, the Updates stack and a link that arrives before Home (signed out, consent, cold start) — dropped on sign-out
- `UNUserNotificationCenterDelegate` methods must stay on the main actor: `nonisolated async` ones finished off-main and a tap from the background crashed ("Call must be made on main thread"). URL scheme needs a partial `Info.plist` excluded from the synchronized folder
- Flows checked by hand in the simulator (foreground, background, signed out); the sign-out cache race (feature 10) applies here too — left for `fix/sign-out-cache-race`
- Details: `context/features/member-updates-push-spec.md`

### 2026-10-05 — Fix: Sign-out Cache Race — Completed
A refresh still in flight at sign-out can no longer write its cache back: a shared `SessionFence` (PoloData) checks the session generation and saves under one `OSAllocatedUnfairLock`, and `signOut()` ends it before clearing. Applied to `PassRepository` (member name + credential in the Keychain), `EventRepository`, `AnnouncementRepository`. 6 new PoloKit tests (185 total).
- PoloKit doesn't enable `NonisolatedNonsendingByDefault`, so a repository's `refresh()` resumes off the main actor and its save could land after the main-actor sign-out; cancelling `.task`s can't stop a response already received
- Race reproduced deterministically (stub held on a `Gate` after signalling it started): red on the old code with "Thandi Mokoena" left in the pass cache, green with the fence
- Details: `context/features/sign-out-cache-race-spec.md`

### 2026-10-05 — Member Sponsorship — Completed
PoloMember gets a Guests tab: sponsor a guest by name and visit date (limit 4 per club month, up to 60 days ahead), show the guest's rotating QR from the sponsor's phone on the visit day, cancel before it (the pass is revoked), cached offline in the Keychain. PoloKit: `Sponsorship` + `SponsorshipPolicy`, `SponsorshipRepository`, shared `DeviceKey`, `/sponsorships` routes, `GuestBadge`; PoloGuard shows GUEST + visit date. 39 new PoloKit tests (224 total) + 20 PoloMember and 2 PoloGuard test functions.
- Slim scope: name + date only, the guest arrives with the sponsor; no invite links, guest app, Wallet, ID/plate or "Sponsored by" at the gate. Visit day and validity travel only inside the club-signed credential, verified (issuer + `.guest` kind) before showing
- Pass and guest credentials share one device key created under a lock, so two first refreshes can't orphan a credential. Statuses Upcoming/Today/Past — the server can't know if a guest entered
- Known limitation: a refresh in flight can briefly overwrite a just-created or cancelled guest until the next refresh. Flow checked by hand in the simulator
- Details: `context/features/member-sponsorship-spec.md`

### 2026-10-05 — Member Privacy — Completed
PoloMember gets a Privacy sheet in the More menu: recorded consent, optional purposes saved immediately, data export shared via `ShareLink`, withdrawal of club access and account deletion — all online only. PoloKit: append-only consent history, `GET /members/me/export`, `DELETE /members/me`, `AccountRepository`; policy v2 without `vehiclePlates`/`photo`. 16 new PoloKit tests (240 total) + 23 PoloMember test functions.
- Withdrawal ≠ deletion: a `PUT` without `accessControl` is recorded, revokes the pass and unfinished guest passes; agreeing again issues a fresh pass (a lost-card revocation isn't replaced). Deletion erases the member and keeps gate scans (pass id only)
- Export is built on the server and passed through unparsed; the file gets complete protection and is removed when the sheet closes and on sign-out. Records drop unknown purposes, so a cached v1 consent still opens the app offline
- Without the `clubUpdates` consent, delivered notifications are removed and foreground banners suppressed. Flows checked by hand in the simulator
- Details: `context/features/member-privacy-spec.md`

### 2026-10-05 — UI Tests & Polish — Completed
XCUITest smoke flows for both apps (guard sign-in → simulated scan → log → sign-out; member OTP → consent → every tab → sign-out) on a clean install via a DEBUG `-uiTesting` launch argument, plus a `swiftui-pro` polish pass over every screen checked on iOS 26 and 18. No new PoloKit tests (240 total) + 1 UI test per app.
- `UITestLaunch` (PoloData) erases Keychain, Application Support, temp and `UserDefaults` before any store opens and zeroes mock latency; a `.combine`d accessibility element is found with `descendants(matching: .any)`, not `otherElements`
- Gate controls forced dark over the camera (unreadable on the iOS 17–18 material), club tint app-wide, category tags no longer brass/amber text on cream, dialogs attached to their triggers
- Deferred: splitting computed `some View` properties into their own view files (skill rule, refactor across most screens)
- Details: `context/features/ui-tests-polish-spec.md`
