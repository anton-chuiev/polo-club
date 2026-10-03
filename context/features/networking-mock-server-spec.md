# Feature 2 — Networking & Mock Server

## Goal

Give both apps a real networking stack (`URLSession` → `APIClient`) whose "backend" is a **stateful in-process mock server**. App code never knows the server is fake: requests go through `URLSession`, get intercepted by `MockURLProtocol`, and are answered by a `MockServer` actor. No UI, no SwiftData, no repositories in this feature.

## Package layout

Add two targets to the umbrella `PoloKit` product.

```
Packages/PoloKit/
  Sources/PoloData/         APIClient, HTTPAPIClient, Endpoint, APIError, DTOs (+ mapping to domain)
  Sources/PoloMockServer/   MockURLProtocol, MockServer actor, MockServerRegistry, routes, DemoIssuerKey
    Resources/              seed fixtures (members.json, passes.json, guards.json)
  Tests/PoloDataTests/
  Tests/PoloMockServerTests/
```

Dependencies: `PoloData` → `PoloDomain`, `PoloSecurity` (credential DTO). `PoloMockServer` → `PoloData` (shares DTOs), `PoloSecurity` (issues credentials), `PoloDomain`. Nothing depends on `PoloMockServer` except the apps' composition roots.

## Domain additions (PoloDomain)

Only what the endpoints below need:
- `ScanEvent` — `id: UUID` (idempotency key), `passId: UUID?`, `gateId: String`, `scannedAt: Date`, `decision: ScanDecision`
- `ScanDecision` — `.allowed` | `.denied(DenyReason)` (a `Codable` mirror of `AccessDecision` without the pass)
- `RevocationList` — `passIds: Set<UUID>`, `cursor: Int` (server version; client sends it back as `since`)

## Networking (PoloData)

- `Endpoint<Response: Decodable>` — method, path, query, body (`Encodable`), `requiresAuth`. Endpoints are static factories, e.g. `Endpoint.revocations(since:)`.
- `protocol APIClient: Sendable` — `func send<R>(_ endpoint: Endpoint<R>) async throws(APIError) -> R`. This is the seam repositories (feature 3) and their tests mock.
- `HTTPAPIClient` — `URLSession` + base URL + `AuthSession` (see Token refresh). Builds `URLRequest`, adds `Authorization: Bearer`, decodes JSON (ISO-8601 dates, camelCase keys).
- `APIError` (typed, `LocalizedError`): `offline`, `unauthorized`, `notFound`, `conflict`, `server(status: Int, code: String?)`, `decoding`, `cancelled`, `transport(URLError.Code)`. `URLError.notConnectedToInternet` / `.networkConnectionLost` map to `offline` — the signal sync code will key on.
- Error body envelope: `{ "error": { "code": "otp_invalid", "message": "…" } }`.
- DTOs are `internal` wire types with `toDomain()` / `init(domain)`; public API returns domain types.

### Endpoints (MVP subset — later features add their own)

| Endpoint | Auth | Used by |
|---|---|---|
| `POST /auth/otp/request` `{phone}` → 204 | – | member sign-in (7) |
| `POST /auth/otp/verify` `{phone, code}` → `{accessToken, refreshToken, memberId}` | – | member sign-in (7) |
| `POST /auth/refresh` `{refreshToken}` → `{accessToken, refreshToken}` | – | `HTTPAPIClient` on 401 |
| `POST /guard/session` `{gateId, pin}` → `{accessToken, refreshToken, gateId}` | – | guard sign-in (5) |
| `GET /members/me` → `Member` | member | profile (8) |
| `POST /passes/credential` `{devicePublicKey}` → `{payload, signature}` (base64) | member | pass (9) |
| `GET /revocations?since=<cursor>` → `{passIds, cursor}` | guard | offline sync (3) |
| `POST /scan-events` `{events: [...]}` → `{accepted: [id], duplicates: [id]}` | guard | outbox upload (3, 6) |

Events, announcements, sponsorship and profile updates are added by their own features (plate lookup moved past the MVP).

## Mock server (PoloMockServer)

- `MockServer` actor — in-memory state seeded from fixtures: members, passes, guards, issued OTPs (demo code is always `123456`, clearly marked), access-token epoch and consumed refresh tokens, revocation list with a monotonically increasing cursor, received scan events keyed by idempotency key.
- Behaviour knobs (all `async` setters on the actor):
  - `latency: Duration` — default `.zero` in tests, ~300 ms in the demo; sleeps through an injected `Clock` so tests stay deterministic.
  - `isOffline: Bool` — every request fails with `URLError(.notConnectedToInternet)`.
  - `failNext(_ count: Int, status: Int)` — error injection for retry/backoff demos.
  - `revoke(passId:)` — demo/test hook that bumps the revocation cursor.
- Routing: `handle(MockRequest) async -> MockResponse` (method, path, query, headers, body ↔ status, headers, body). Pure value types, testable without `URLProtocol`.
- `MockURLProtocol` — `URLProtocol` subclass registered via `URLSessionConfiguration.protocolClasses`. `URLProtocol` instances are created by the system, so the handler is looked up in a `MockServerRegistry` (lock-protected dictionary) by an `X-Mock-Server` header that the session configuration adds. The registry stores a handler closure `@Sendable (MockRequest) async -> MockResponse`, not the server: `MockServer` registers its `handle`, client unit tests register a canned stub. Each test gets its own handler ⇒ parallel tests don't share state.
- Convenience: `MockServer.makeSession()` returns a `URLSession` wired to that server instance; `MockURLProtocol.makeSession(handler:)` does the same for any handler.
- `DemoIssuerKey` — fixed raw Curve25519 private key, **demo fixture only, never a real secret**; used by the server's `PassIssuer`. Its public half is exposed from `PoloSecurity` as `ClubKeys.demoIssuerPublicKey` (the guard bundles only the public key).

## Implementation notes (decided while building)
- DTOs and `JSONCoding` use Swift's `package` access level: shared by `PoloData` and `PoloMockServer` (one wire format, no drift) without becoming public API.
- Endpoints are built by a `PoloAPI` namespace (`client.send(PoloAPI.me)`); `Endpoint` carries a decode-and-map closure, so a DTO → domain mapping failure surfaces as `.decoding`.
- Extra `APIError.invalidRequest` for a request that can't be built (bad path, unencodable body).
- An authenticated call without a token fails locally with `.unauthorized` and sends nothing.
- Demo tokens are readable (`access:<principal>:<epoch>`, `refresh:<principal>:<nonce>`), so a session survives an app relaunch even though the in-memory server doesn't.
- OTP: `/auth/otp/request` always returns 204 (no member enumeration); `verify` needs a prior request for a known phone + the demo code.
- `URLSession` hands `URLProtocol` the body as `httpBodyStream`, not `httpBody` — `MockURLProtocol` reads the stream.
- Knob setters are `setOffline(_:)` / `setLatency(_:)`; `storedScanEvents` exposes what reached the server.

## Token refresh (added after review)

The server's 401 is the **only** source of truth for token validity. The client never sees or reasons about an expiry time — client clocks drift and the server may invalidate a token early anyway, so a 401 path is needed regardless and proactive refresh would only be a second code path to keep correct.

- **Wire:** sign-in (`/auth/otp/verify`, `/guard/session`) returns `accessToken` + `refreshToken`. New `POST /auth/refresh {refreshToken}` → new pair (internal `PoloAPI` endpoint, used only by the client).
- **Server:** access tokens carry an epoch; `expireAccessTokens()` bumps it, invalidating every outstanding access token (demo/test knob). Refresh tokens **rotate**: each is single-use; reuse → 401 `refresh_token_invalid`. DEMO compromise: consumed refresh tokens are remembered in memory only, so after an app relaunch an old one works once more.
- **`AuthSession` actor (PoloData)** holds the current `AuthTokens` and coordinates refresh:
  - **single-flight** — the first 401 starts one refresh `Task`; concurrent 401s await the same task;
  - **token comparison** — a request reports the token it was rejected with; if the session already holds a newer one, it retries with that, no refresh;
  - refresh 401 → session ends (tokens cleared) → `.unauthorized`; refresh `.offline` / other errors → tokens kept, error surfaced;
  - `end()` during an in-flight refresh wins: the late result is discarded.
- **`HTTPAPIClient`** takes an `AuthSession` instead of a token closure. On 401 for an authenticated endpoint: get a valid token from the session, **retry exactly once**; a second 401 surfaces as `.unauthorized` (no loop).
- Who calls `AuthSession.start(_:)` after sign-in and persists tokens (Keychain) is feature 7; routing to sign-in on `.unauthorized` is the coordinators' job.

**Tests:**
- 401 → one refresh → retry with the new token succeeds;
- N concurrent requests all rejected → exactly one refresh, all succeed with the new token. The 401s are released together through a barrier; the asserted invariant holds under any interleaving, so the test is deterministic in outcome;
- 401 with an already-replaced token → retry without refresh;
- refresh 401 → `.unauthorized` and tokens cleared; refresh offline → `.offline`, tokens kept;
- retry rejected again → `.unauthorized`, refresh called once;
- `end()` during an in-flight refresh → tokens stay cleared, caller gets `.unauthorized`;
- server: expired access → 401; refresh → working pair; reused refresh token → 401;
- integration: sign in, `expireAccessTokens()`, `GET /members/me` still succeeds transparently.

## Out of scope
- Repositories, SwiftData cache, Outbox, SyncEngine, retry/backoff policy (feature 3).
- Token storage in the Keychain, device key generation (features 7, 9).
- Endpoints for later features (see table note).

## Tests (Swift Testing)

**PoloDataTests** — unit tests of `HTTPAPIClient` in isolation: a stub handler via `MockURLProtocol.makeSession(handler:)` returns canned status + real wire JSON and records the request (no server logic, no network):
- builds method/path/query/body and adds the bearer token only when `requiresAuth`;
- decodes a success body into domain types (Member, RevocationList, credential);
- error envelope + 401 → `unauthorized`; 404 → `notFound`; 500 → `server(status:code:)`;
- `URLError.notConnectedToInternet` → `offline`; undecodable body → `decoding`.

**Integration (one test)** — `HTTPAPIClient` → `URLSession` → `MockURLProtocol` → `MockServer`: OTP sign-in, then `GET /members/me` with the returned token. Catches wiring mistakes (protocol classes, registry header) nothing else would.

**PoloMockServerTests** — `MockServer.handle` directly:
- OTP: wrong code rejected, `123456` returns a token; guard PIN likewise;
- auth: no token → 401; a valid token of the other role → 403 (so the client doesn't refresh for it);
- `/passes/credential` returns a credential that `PassVerifier` with `ClubKeys.demoIssuerPublicKey` accepts;
- `/scan-events`: re-sending the same idempotency key lands in `duplicates`, stored once;
- `/revocations?since=`: returns only revocations after the cursor; cursor advances after `revoke`;
- `failNext` fails exactly N requests; `isOffline` fails all until cleared;
- `DemoIssuerKey` public half equals `ClubKeys.demoIssuerPublicKey`.

## Done when
- Both apps build and can import `PoloData` and `PoloMockServer`.
- PoloKit tests are green on the iOS 26.2 simulator (run from `Packages/PoloKit`).
