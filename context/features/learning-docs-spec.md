# Feature 15 — Learning Docs

## Goal

Interview prep for the StartupSoft iOS role: one learning doc per technology used in PoloClub, so the author can explain and defend every choice in the project — what the technology is, how this codebase uses it, which trade-offs were taken, what broke along the way — followed by interview questions with answers.

Docs only: no source code changes, no tests.

## Layout

```
docs/learning/
  README.md                 language picker (EN / RU)
  en/README.md              topic index + 2-minute project pitch
  en/<topic>.md             13 topics
  ru/README.md              same, in Russian
  ru/<topic>.md
```

The Russian copy is a translation of the English one with the same structure and links. Code identifiers, file paths, API names and quoted error messages stay in English.

## Topics

| File | Covers |
|---|---|
| `swift-concurrency` | Swift 6 strict concurrency, actors, `Sendable`, `@MainActor`, single-flight (`AuthSession`, `SyncEngine`), `SessionFence`, `NonisolatedNonsendingByDefault` |
| `swiftui-architecture` | Clean Architecture + MVVM + Coordinator, `@Observable`, DI through `AppContainer`, `NavigationStack` routing, `HomeRouter`, Liquid Glass with fallback |
| `spm-modularization` | PoloKit modules, dependency direction, `public` / `package` / `internal` |
| `cryptokit-pass-tokens` | Ed25519, club-signed credential + device signature, 30 s rotation, clock skew, `PC1.` format, offline `PassVerifier` |
| `qr-scanning` | CoreImage QR generation, VisionKit `DataScannerViewController`, AVFoundation fallback |
| `networking-mock-server` | `APIClient`, typed `APIError`, `MockURLProtocol` + `MockServer` actor, 401-driven refresh |
| `swiftdata-offline-sync` | `@ModelActor`, outbox, idempotency, `SyncEngine`, conflict resolution, migration traps |
| `keychain-secure-storage` | Keychain items, accessibility classes, device key, why not the Secure Enclave |
| `passkit-wallet` | Mocked `WalletService`, what a real pass needs |
| `eventkit-calendar` | `EKEventEditViewController` without a permission prompt, club time zone |
| `push-deep-links` | `UNUserNotificationCenter`, `simctl push`, `poloclub://`, main-actor delegate crash |
| `popia-privacy` | Consent versioning, withdrawal vs deletion, export, no personal data in logs |
| `testing` | Swift Testing, protocol-seam mocks, determinism (`Gate`, `ManualSleeper`), XCUITest with `-uiTesting` |

## Per-topic structure

1. **In one paragraph** — what the technology is and why the project needs it
2. **How PoloClub uses it** — the real types, with repo-relative `path:line` references
3. **Decisions & trade-offs** — what was chosen, what was rejected, why
4. **Gotchas we hit** — bugs and surprises from the build (from the feature specs and History)
5. **Interview questions** — 10–15, basic → senior, each with a concise answer; anchored to this codebase where possible

## Sources

- Code on `main` (PoloKit, PoloMember, PoloGuard) — every `path:line` reference checked against the file
- `context/features/*-spec.md` and the History in `context/current-feature.md`
- Apple API claims beyond what the code shows checked with Apple docs MCP / Context7

## Out of scope

- Generic tutorials unrelated to the code; topics not used in the project
- Keeping the docs in sync automatically — line references are a snapshot of `main` at the time of writing
