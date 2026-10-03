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
| 6 | `guard-log-sync` | Scan log pending/synced, sync banner, Offline toggle, manual lookup by plate/ID |
| 7 | `member-auth-consent` | Mock OTP sign-in, POPIA consent flow |
| 8 | `member-profile` | SA ID number, vehicle plates, photo |
| 9 | `member-pass-wallet` | Pass card with rotating QR, offline, Add to Wallet (mocked `WalletService`) |
| 10 | `member-schedule` | Schedule + Calendar, EventKit |
| 11 | `member-updates-push` | Announcements, push via `simctl`, deep links |
| 12 | `member-sponsorship` | Sponsor a guest → date-bound guest pass, monthly limit |
| 13 | `member-privacy` | Withdraw consent, export data (ShareLink JSON), delete account |
| 14 | `ui-tests-polish` | XCUITest smoke for both apps, Liquid Glass polish |
| 15 | `learning-docs` | `docs/learning/*.md` per technology + interview questions |
