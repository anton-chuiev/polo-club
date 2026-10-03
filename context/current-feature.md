# Current Feature: Networking & Mock Server

## Status

<!-- Not Started|In Progress|Completed -->

In Progress

## Goals

<!-- Goals & requirements -->

- New PoloKit targets `PoloData` (networking only) and `PoloMockServer`, both in the umbrella `PoloKit` product
- `APIClient` protocol (typed `APIError`) + `HTTPAPIClient` on `URLSession` with bearer auth, JSON DTOs mapped to domain types
- MVP endpoints: OTP request/verify, guard session, `members/me`, `passes/credential`, `revocations?since=`, `scan-events` (idempotent batch)
- `MockServer` actor with seeded fixture state, latency (injected clock), offline mode, `failNext` error injection, `revoke` hook
- `MockURLProtocol` + lock-protected `MockServerRegistry` of handler closures keyed by header: server or test stub, isolated per test
- Demo issuer key fixture in the mock server; public half as `ClubKeys.demoIssuerPublicKey` in `PoloSecurity`
- Domain additions: `ScanEvent`, `ScanDecision`, `RevocationList`
- Token refresh driven only by the server's 401: `AuthSession` actor with single-flight refresh, rotating refresh tokens, one retry per request
- Tests: `PoloDataTests` (client unit tests with stub handler + one integration test via MockServer) + `PoloMockServerTests` (routing, auth, idempotency, cursor, knobs)

## Notes

<!-- Any extra notes -->

- No repositories, SwiftData, Outbox or retry policy — that's feature 3 (`offline-sync`)
- Endpoints for events, announcements, sponsorship, profile updates, plate lookup arrive with their features
- Demo OTP is always `123456`; demo keys are fixtures, clearly marked
- Spec: `context/features/networking-mock-server-spec.md`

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
