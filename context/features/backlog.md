# Feature Backlog

In order. Each feature = its own spec in `context/features/<name>-spec.md`, branch `feature/<name>`, PR into `main`.
If time is short before the interview: 0–6 (guard is the critical requirement) → 7, 9 → the rest.

| # | Feature | Scope |
|---|---|---|
| 0 | `setup` | git, private repo, Claude context/skills, Swift 6, shared schemes, Claude Design prompts |
| 1 | `domain-security` | PoloDomain entities; `PassToken` sign/verify (Ed25519, 30s rotation, clock skew); QR generation |
| 2 | `networking-mock-server` | `APIClient`, endpoints, DTOs, `MockURLProtocol`, `MockServer` actor, JSON fixtures |
| 3 | `offline-sync` | SwiftData models, Outbox (idempotency keys), SyncEngine, ConflictResolver |
| 4 | `design-system` | Tokens/components from Claude Design (fallback: club palette), `GlassCard` with material fallback |
| 5 | `guard-scanner` | Guard sign-in + gate, DataScanner/AVFoundation, simulator "Simulate scan", ALLOW/DENY result + haptics |
| 6 | `guard-log-sync` | Scan log pending/synced, sync banner, Offline toggle; anti-passback. Carry-over from 5: `PassVerifier` returns the pass id on denies past the issuer check (revoked/expired/stale/wrong device) so denied scans log it; `SyncEngine` publishes run reports (`AsyncStream<SyncReport>`) for the banner, and the coordinator signs out on a timer-run `.unauthorized` |
| 7 | `member-auth-consent` | Mock OTP sign-in, POPIA consent flow |
| 8 | ~~`member-profile`~~ | Moved to "After the MVP" |
| 9 | `member-pass-wallet` | Pass card with rotating QR, offline, Add to Wallet (mocked `WalletService`). Carry-over from 5: `/passes/credential` must skip revoked passes (the seed has a revoked pass for James) |
| 10 | `member-schedule` | Schedule + Calendar, EventKit |
| 11 | `member-updates-push` | Announcements, push via `simctl`, deep links |
| 12 | `member-sponsorship` | Sponsor a guest → date-bound guest pass, monthly limit |
| 13 | `member-privacy` | Withdraw consent, export data (ShareLink JSON), delete account. Carry-over from 8 (deferred): `consent-policy.json` still offers the optional `vehiclePlates`/`photo` purposes ("add them in your profile") with no profile to collect them — drop them or reword |
| 14 | `ui-tests-polish` | XCUITest smoke for both apps, Liquid Glass polish. Carry-over from 5: guard smoke flow sign-in → simulate scan → sign-out covers `AppCoordinator` routing (no unit tests for it) |
| 15 | `learning-docs` | `docs/learning/*.md` per technology + interview questions |
| 16 | `pass-qr-tool` (chore, after both apps are done) | Mac utility `Tools/PassQRDisplay` (SwiftPM, depends on `Packages/PoloKit`; PoloKit gains `.macOS(.v14)`): live `DemoScanGenerator` QR per scenario for scanning with PoloGuard on a real iPhone; `Tools/pass-qr.sh` builds `PassQR.app` into `~/Applications`. Prototype from feature 5 lived only in a session scratchpad |

## After the MVP

Deliberately left out of the MVP — the guard app's focus is offline QR scanning, and the member app collects no personal data that nothing uses.

| Feature | Scope |
|---|---|
| `guard-manual-lookup` | Guard finds a pass by number plate / SA ID when no QR can be shown. Online only (`POST /guard/lookup`, plate in the body, not the URL) — no member roster on the guard device, hashed plates/IDs are brute-forceable. Server returns the pass + "First L." for a visual check, not stored; the guard decides with the same rules as a QR scan (revocations, validity, anti-passback). `ScanEvent.method` (`qr`/`manual`) for audit needs a SwiftData schema V2: store it as a `String` with a default (a Codable enum attribute isn't filled by lightweight migration → crash on read) and redeclare every model in V2 (a model class shared by two schema versions breaks the other one) |
| `member-profile` | Profile/KYC screen: SA ID number, vehicle plates, photo, each gated by its consent purpose; versioned last-writer-wins for the profile (deferred from feature 3). Left out because nothing in the MVP consumes the data: plates and SA ID only matter for `guard-manual-lookup`, and collecting unused personal data goes against POPIA minimality. Draft spec with open questions: `context/features/member-profile-spec.md` |
