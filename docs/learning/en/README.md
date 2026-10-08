# PoloClub Learning Docs (English)

[Русская версия](../ru/README.md)

## The project in 2 minutes

**What it is.** An MVP for a private polo club. There are two SwiftUI apps on one shared Swift package:

- **PoloMember** is the member app. It has OTP sign-in, a POPIA consent screen, a digital pass with a rotating QR code and an "Add to Apple Wallet" button, the club schedule with Add to Calendar, club updates with push notifications and deep links, guest sponsorship, and a Privacy screen (export, withdrawal, deletion).
- **PoloGuard** is the gate app. A guard signs in at a gate, scans passes and gets ALLOW/DENY. **This must work with no connectivity.** Scans are logged locally and synced later.

**The hard requirement is offline validation.** The guard device holds only two things: the club's **public** key and a cached revocation list. A member's QR code carries a **club-signed credential** (Ed25519) bound to the member's device key. The device signs that credential again every 30 seconds. To decide offline, the guard checks:

1. the club signature,
2. the device signature,
3. the time window (± one window for clock skew),
4. the validity dates,
5. the revocation list,
6. anti-passback, against the local scan log.

Because the code changes every 30 seconds, a screenshot stops working within about a minute. A copied credential is useless on another phone, because it is bound to the original device's key.

**Architecture.**

- Clean Architecture (Domain / Data / Presentation) + MVVM + Coordinator, on Swift 6 strict concurrency.
- Shared code lives in the local package `PoloKit`, split into five modules:
  - `PoloDomain` — entities, rules, repository protocols
  - `PoloSecurity` — tokens, QR
  - `PoloData` — networking, SwiftData, Keychain, sync
  - `PoloMockServer` — the in-process backend
  - `PoloDesign` — tokens and components
- The apps contain only Presentation code and a composition root (`AppContainer` + `AppCoordinator`).

**No real backend.** `URLSession` is wired to an in-process `MockServer` actor through a custom `URLProtocol`. Swapping in a real server would be a base URL change. The server is stateful: it keeps tokens with refresh rotation, revocations with a cursor, idempotent scan uploads and consent history. It also has knobs for demos: offline mode, latency and injected failures.

**Testing.**

- 240 Swift Testing tests in PoloKit, plus unit tests for the view models of both apps.
- They mock at protocol seams, stub responses with real wire JSON and are deterministic: there are no sleeps, and gates and barriers control the timing.
- One XCUITest smoke flow per app.

## Topics

| # | Topic | One-line hook |
|---|---|---|
| 1 | [Swift Concurrency](swift-concurrency.md) | Actors, single-flight refresh, a lock-based session fence, and why the package and the apps have different default isolation |
| 2 | [SwiftUI Architecture](swiftui-architecture.md) | Clean Architecture + MVVM + Coordinator with `@Observable`, closures as seams, `HomeRouter` for deep links, Liquid Glass with a fallback |
| 3 | [SPM Modularization](spm-modularization.md) | Five modules in one package, one-way dependencies, `package` access for the shared wire format |
| 4 | [CryptoKit Pass Tokens](cryptokit-pass-tokens.md) | Two Ed25519 signatures, 30 s windows, a `PC1.` wire format, offline `PassVerifier` |
| 5 | [QR Generation & Scanning](qr-scanning.md) | CoreImage generation, VisionKit `DataScannerViewController` with an AVFoundation fallback |
| 6 | [Networking & Mock Server](networking-mock-server.md) | Typed `APIError`, `Endpoint<Response>`, `MockURLProtocol` + `MockServer` actor, 401-driven refresh |
| 7 | [SwiftData & Offline Sync](swiftdata-offline-sync.md) | `@ModelActor`, the outbox, idempotency keys, cursor-based revocations, backoff, migration traps |
| 8 | [Keychain & Secure Storage](keychain-secure-storage.md) | `KeychainValueStore`, accessibility classes, the device key, why not the Secure Enclave |
| 9 | [PassKit & Wallet](passkit-wallet.md) | A mocked `WalletService` and what a real `.pkpass` flow needs |
| 10 | [EventKit & Calendar](eventkit-calendar.md) | `EKEventEditViewController` with no permission prompt; the club time zone |
| 11 | [Push & Deep Links](push-deep-links.md) | `simctl push`, `poloclub://`, `HomeRouter`'s pending link, the main-actor delegate crash |
| 12 | [POPIA & Privacy](popia-privacy.md) | Versioned per-purpose consent, withdrawal vs deletion, export, data minimisation |
| 13 | [Testing](testing.md) | Swift Testing, protocol-seam mocks, real wire JSON, `Gate` / `Barrier` / `ManualSleeper`, XCUITest |
| 14 | [One Pass, End to End](pass-qr-walkthrough.md) | Line-by-line walkthrough: credential issue → member signs and renders the QR → guard scans and verifies → scan log |
| 15 | [Pivot: Hotels, Villas, Events](pivot-events-venues.md) | Thought experiment: what changes in security, the credential, the apps and POPIA if the club becomes a chain of event venues |

## How each file is structured

1. **In one paragraph**: what the technology is and why the project needs it.
2. **How PoloClub uses it**: the real types, with `path:line` references.
3. **Decisions & trade-offs**: what we chose, what we rejected and why.
4. **Gotchas we hit**: real bugs and surprises from the build.
5. **Interview questions**: basic to senior, each with a short answer.

The exceptions are topic 14 (a line-by-line walkthrough of one flow across several modules) and topic 15 (reasoning about a business-model change): they aren't technology overviews, so they have their own structure.
