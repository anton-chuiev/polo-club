# Current Feature: Offline Sync

## Status

<!-- Not Started|In Progress|Completed -->

In Progress

## Goals

<!-- Goals & requirements -->

- SwiftData persistence in `PoloData`: `ScanEventRecord` (unique idempotency key, `syncedAt == nil` = outbox), `RevokedPassRecord`, `SyncCursorRecord`; `PoloStore(inMemory:)`; all access through a `@ModelActor` `LocalStore`
- `ScanLogRepository` (`record`, `recent`, `pendingCount`) and `RevocationRepository` (`revokedPassIds`) protocols in `PoloDomain`, SwiftData implementations in `PoloData`; `@Model` types never leave `PoloData`
- `SyncEngine` actor: single-flight `syncNow()` — pull revocations by cursor, then push pending scans in batches of 50; `accepted` and `duplicates` both mark synced; periodic `start(interval:)`/`stop()` on an injected clock
- Error policy: offline → quiet `.offline` report, nothing marked; 5xx/transport → `.failed` + `RetryPolicy` backoff on the loop; unauthorized/decoding → `.failed`; pending scans are never dropped
- `ConflictResolver`: revocations server-wins (additive merge; server cursor regression → refetch from 0 and replace); scan events append-only, dedup by idempotency key
- Swift Testing coverage: repositories, resolver, sync engine (offline, 5xx, duplicates, batching, single-flight), retry policy, one `MockServer` integration test

## Notes

<!-- Any extra notes -->

- Spec: `context/features/offline-sync-spec.md`
- No UI (scan log/banner/Offline toggle = feature 6); no gate wiring (feature 5)
- Member profile versioned LWW deferred to feature 8 — no profile write endpoint or `version` field yet
- No `NWPathMonitor`: the mock server's offline mode is invisible to it; periodic loop + manual sync cover the demo
- Tests: in-memory `ModelContainer`, existing `StubbedClient` with real wire JSON, injected clock, `Barrier` for single-flight — no sleeping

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
