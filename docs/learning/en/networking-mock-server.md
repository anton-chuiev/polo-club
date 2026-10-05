# Networking & the In-Process Mock Server

## In one paragraph

There is no real backend. Even so, the apps use a real networking stack: `URLSession` → an `APIClient` protocol → typed endpoints → DTOs mapped to domain types, plus 401-driven token refresh. The trick is a custom `URLProtocol` (`MockURLProtocol`). It intercepts every request of a dedicated `URLSession` and hands it to an in-process, stateful `MockServer` actor. Nothing in the client knows the server is fake, so switching to a real API would be a base URL and session change. The server also gives demos and tests knobs: offline mode, latency, injected failures, token expiry and revocations.

## How PoloClub uses it

### Client (`Packages/PoloKit/Sources/PoloData/`)

- **`APIClient`**: `func send<Response>(_ endpoint: Endpoint<Response>) async throws(APIError) -> Response` (`APIClient.swift:4`). This is the seam that repositories and tests depend on.
- **`Endpoint<Response>`** (`Endpoint.swift:12`): method, path, query, body (`any Encodable & Sendable`), `requiresAuth`, and a `decode` closure that decodes the DTO **and** maps it to the domain type. A mapping failure therefore surfaces as `.decoding`.
- **`PoloAPI`** (`PoloAPI.swift:7`): a namespace of endpoint factories, e.g. `client.send(PoloAPI.me)`. DTOs (`DTOs/*.swift`) are `package`-scoped and each has `toDomain()`.
- **`APIError`** (`APIError.swift:4`) is a typed error:
  - `offline`, `unauthorized`, `notFound`, `conflict`;
  - `server(status:code:)` (with the code from the error envelope);
  - `decoding`, `invalidRequest`, `cancelled`, `transport(URLError.Code)`.
  - `URLError` codes map to `offline`/`cancelled`/`transport` (`APIError.swift:39`); statuses map 401/404/409 to cases (`APIError.swift:50`).
- **`HTTPAPIClient`** (`HTTPAPIClient.swift:5`):
  - builds the `URLRequest`;
  - adds `Bearer` only when `requiresAuth`;
  - fails locally with `.unauthorized` if there's no session (`HTTPAPIClient.swift:19`);
  - on a 401 asks `AuthSession` for a fresh token and **retries exactly once** (`HTTPAPIClient.swift:23`). A second 401 propagates, so there is no refresh loop.
- **`AuthSession`** actor (`AuthSession.swift:7`): holds the tokens and runs a single-flight refresh (see [Swift Concurrency](swift-concurrency.md)). `onChange` keeps the Keychain copy in step, including rotated refresh tokens (`PoloMember/App/AppContainer.swift:43`).
- **`JSONCoding`** (`JSONCoding.swift:4`): one shared encoder/decoder (ISO-8601 dates, sorted keys). It is used by both the client and the server, so the wire format can't drift.

### Server (`Packages/PoloKit/Sources/PoloMockServer/`)

- **`MockURLProtocol`** (`MockURLProtocol.swift:7`):
  - `makeSession(handler:)` registers a handler under a random id in `MockServerRegistry`;
  - it builds an **ephemeral** `URLSessionConfiguration` with `protocolClasses = [MockURLProtocol.self]` and an `X-Mock-Server: <id>` header;
  - `startLoading` looks up the handler, runs it in a `Task`, and reports the response or the error to `client`;
  - `stopLoading` cancels the task.
- **Why the registry?** `URLProtocol` instances are created by the URL loading system, so you can't inject a server into them. Every session gets its own handler, which keeps parallel tests isolated (`MockServerRegistry.swift:4`).
- **`MockServer`** actor (`MockServer.swift:7`):
  - in-memory state: members, passes, revocations with a cursor, scan events, consent history, sponsorships;
  - `route(_:)` switches on `(method, path)` (`MockServer+Routes.swift:45`);
  - `withMember` / `withGuard` authenticate. 401 means "who are you?", so the client refreshes; 403 means "not for your role", so it must not (`MockServer+Routes.swift:260`).
- **Demo tokens** are readable: `access:<principal>:<epoch>`, `refresh:<principal>:<nonce>` (`MockServer+Routes.swift:33`). Sessions survive an app relaunch even though the in-memory server restarts. `expireAccessTokens()` bumps the epoch, which invalidates every access token at once. Refresh tokens are **single-use** (rotation).
- **Knobs**: `setOffline` (throws `URLError(.notConnectedToInternet)`), `setLatency`, `failNext(count, status:)`, `expireAccessTokens`, `revoke(passId:)`, `bumpConsentPolicyVersion` (`MockServer.swift:82`).
- **Fixtures**: `members.json`, `passes.json`, `events.json` (day offsets from today), `announcements.json` (minutes ago) and others, loaded through `Bundle.module`.
- **OTP privacy**: `/auth/otp/request` always returns 204, so the endpoint doesn't reveal which phone numbers belong to members (`MockServer+Routes.swift:72`).

## Decisions & trade-offs

- **401 is the only expiry signal.** There's no client-side `expiresAt`. Client clocks drift, and a server can revoke early, so a 401 path is needed anyway. A proactive refresh would only add a second path to keep correct.
- **Retry once.** It avoids infinite loops. A rejected refresh token ends the session (tokens cleared → the coordinator signs out). An offline refresh keeps the session for later.
- **`URLProtocol` instead of a fake `APIClient` in the app.** The whole stack is exercised: request building, headers, body encoding, status mapping, decoding. A fake client would hide wiring bugs.
- **Two levels of tests.** `HTTPAPIClient` is tested against a **canned stub** handler (`StubbedClient`) returning real wire JSON, with no server logic. The server is tested by calling `MockServer.handle` directly. One integration test covers the full chain.
- **`package` DTOs** shared by the client and the server: one definition of the wire format.
- **DEMO compromises, documented in code**: readable tokens, consumed refresh tokens remembered only in memory, a fixed OTP `123456`.

## Gotchas we hit

- **`URLSession` passes the body to a `URLProtocol` as `httpBodyStream`, not `httpBody`.** The mock reads the stream (`MockURLProtocol.swift:84`).
- **Each app runs its own in-process server.** "Revoke my pass" in PoloMember never reaches PoloGuard's server, so cross-app revocation can't be demoed. The guard's seed includes a revoked pass instead.
- **The server forgets state on relaunch** (consents, revocations). The member app re-checks only the consent *policy version* at launch, not the server record.
- **Header names are case-insensitive.** `MockRequest` lowercases keys (`MockHTTP.swift:26`).
- `stopLoading` can come before the handler finishes. After cancellation the protocol must not call its client again (`MockURLProtocol.swift:46`).

## Interview questions

1. **How would you mock the network without changing production code?**
   Register a custom `URLProtocol` on a `URLSessionConfiguration.protocolClasses` (or globally). It intercepts requests and returns canned or computed responses, and the client code stays unchanged.

2. **Why a typed `APIError` instead of passing `Error` around?**
   Callers handle meaningful cases (`offline` → keep the cache and show a notice; `unauthorized` → sign out; `conflict` → reload) with exhaustive `catch`. UI messages come from one `LocalizedError` mapping.

3. **Explain your token refresh flow.**
   The request gets a 401. The client asks `AuthSession` for a fresh token, passing the rejected one:
   - if the session already holds a newer token, it returns that one;
   - otherwise it starts or joins one refresh task.
   The request is retried once. If the refresh comes back 401, the session ends. If it fails offline, the tokens are kept.

4. **Why compare the rejected token before refreshing?**
   Several requests can fail with the same stale token. Once the first refresh has finished, the late 401s should retry with the new token, not trigger another refresh. With refresh-token rotation, a second refresh would even be rejected as reuse.

5. **What is refresh-token rotation, and why use it?**
   Each refresh returns a new pair and invalidates the old refresh token. A stolen refresh token gets one use, and reuse is detectable.

6. **401 vs 403?**
   401: unauthenticated, so the token is invalid or missing and a refresh may help. 403: authenticated but not allowed. Refreshing won't help and must not be attempted.

7. **How do you keep DTOs from leaking into the UI?**
   DTOs are `package`-scoped in the Data module. `Endpoint.decode` maps them to domain types immediately, and mapping failures become `.decoding`.

8. **How do you simulate offline and flaky networks in tests?**
   The handler throws `URLError(.notConnectedToInternet)` (→ `.offline`) or returns injected 5xx statuses. The mock server has `setOffline` and `failNext`. Latency is injectable, with a test clock.

9. **Why use an ephemeral session for the mock?**
   No disk cache, no cookies, no credential storage, so state can't leak between sessions or tests.

10. **How would you swap the mock for a real backend?**
    Build `HTTPAPIClient` with `URLSession.shared` (or a configured session) and the real base URL instead of `server.makeSession()`. The repositories, endpoints and DTOs stay the same.

11. **What's the risk of a mock server in the app binary?**
    Demo code shipping to production, and divergence from the real API. Mitigations: a separate module, DEBUG knobs behind `#if DEBUG`, shared DTOs, and contract tests with the real wire JSON.

12. **How do you prevent user enumeration through auth endpoints?**
    Return the same response whether or not the account exists (OTP request → always 204). Rate-limit, and make errors uniform.

13. **How does the client avoid sending an unauthenticated request it knows will fail?**
    If the endpoint requires auth and there's no access token, it throws `.unauthorized` locally without hitting the network.
