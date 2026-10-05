# Current Feature: Member Privacy

## Status

<!-- Not Started|In Progress|Completed -->

In Progress

## Goals

<!-- Goals & requirements -->

- Privacy settings screen in PoloMember, reachable from the Home "More" menu: shows the accepted consent (policy version, date, granted purposes)
- Change consent: toggle optional purposes and re-record the consent; withdrawing `clubUpdates` stops club notifications; withdrawing the required `accessControl` means the member can no longer hold a pass (flow defined in the spec)
- Export my data: a JSON of what the club holds about the member (profile, consent history, passes, scans/sponsorships as applicable), shared via `ShareLink`
- Delete account: server removes the member's data and revokes their pass + guest passes; the app wipes all local state (session, consent, pass, device key, caches, Wallet/read flags) and returns to sign-in
- Mock server routes + `PoloData` repository methods for withdraw/export/delete, with typed `APIError`s
- Carry-over from feature 8: `consent-policy.json` still offers `vehiclePlates`/`photo` ("add them in your profile") with no profile to collect them — drop them or reword
- Unit tests for the repository, server routes and view models; no personal data in logs

## Notes

<!-- Any extra notes -->

- Spec: `context/features/member-privacy-spec.md`
- Existing pieces: `ConsentRepository` (`policy`, `record`, `accept`), routes `GET /consent/policy`, `GET|PUT /members/me/consent`, `GET /members/me`; consent cached in the Keychain; sign-out already clears pass, device key, Wallet flags and caches behind `SessionFence`
- Decisions:
  1. Withdrawing consent ≠ deleting the account. Consent history is append-only: a withdrawal is a new record. Withdrawing an optional purpose just re-records consent. Withdrawing `accessControl` (after a confirmation that explains the consequences) makes the server revoke the member's pass and future guest passes so offline guards deny them; the app clears local pass/guest data and routes to the consent screen. Re-consent issues a new pass. Account deletion is a separate, explicit action: the server erases personal data and keeps only pseudonymised gate logs (pass id, no name) as a security record
  2. Drop `vehiclePlates`/`photo` from the policy and bump it to version 2 (any policy change = new version; cached members re-consent on the next online launch). Old records that still contain the removed purposes must decode
  3. Export is built on the server (`GET /members/me/export`) — the club is the source of truth and holds data the device doesn't (consent history, gate scans from guard devices, sponsorships). Machine-readable JSON, the app saves it to a file and shares it via `ShareLink`
  4. Export, withdrawal and deletion are online only — offline shows an error, no outbox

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
