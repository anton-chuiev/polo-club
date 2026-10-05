# SPM Modularization (PoloKit)

## In one paragraph

All shared code lives in one local Swift package, `Packages/PoloKit`. It has five targets, and dependencies point in one direction only. The two apps link one umbrella product and import the modules they need. Modules make the architecture's boundaries something the compiler enforces. For example, `PoloDomain` cannot import SwiftData, because it doesn't depend on anything. Modules also keep build times down and allow most logic to be tested with `swift test` without a host app.

## How PoloClub uses it

`Packages/PoloKit/Package.swift`:

```
PoloDomain      (no deps)          entities, rules, repository protocols, GateDecision
PoloSecurity    → PoloDomain       CryptoKit tokens, PassVerifier, QR generation
PoloData        → Domain, Security APIClient, DTOs, SwiftData, Keychain, SyncEngine, repositories
PoloMockServer  → Domain, Security, Data   MockServer actor, MockURLProtocol, JSON fixtures (resources)
PoloDesign      (no deps)          tokens + SwiftUI components
```

- **One umbrella library product** `PoloKit` with all five targets (`Packages/PoloKit/Package.swift:11`). The Xcode project links the package once, and each file imports exactly the modules it uses (`import PoloData`, `import PoloDomain`).
- **Platforms**: `.iOS(.v17)`. Tools version 6.2, so Swift 6 language mode.
- **Resources**: `PoloMockServer` has `resources: [.process("Resources")]` for `events.json`, `announcements.json` and similar fixtures, loaded with `Bundle.module`.
- **Test targets per module**: `PoloDomainTests`, `PoloSecurityTests`, `PoloDataTests`, `PoloMockServerTests`. They are run from `Packages/PoloKit`, because the project-level PoloKit scheme has no test action.
- **`PoloDesign` has no dependency on the Domain**: components take plain values. Mapping from domain to component (`ScanDecision` → `StatusChip.Status`) happens in the app that needs it.

### Access levels as architecture

| Level | Used for | Example |
|---|---|---|
| `public` | Module API the apps use | `PassRepository`, `SyncEngine`, `PoloAPI.me` |
| `package` | Shared between PoloKit modules, invisible to the apps | `JSONCoding` (`PoloData/JSONCoding.swift:4`), all DTOs (`DTOs/CredentialDTOs.swift:5`), `PoloAPI.sponsorships` |
| `internal` | Implementation details | `LocalStore`, `ConflictResolver`, `CredentialClaims`, `PresentationToken`, SwiftData `@Model` types |

`package` (Swift 5.9+) solved a real problem. The client (`PoloData`) and the mock server (`PoloMockServer`) must share **one** wire format: the DTOs and the encoder settings. That way they can't drift apart. But DTOs shouldn't become public API of the app layer.

### Hard rules the modules enforce

- SwiftData `@Model` types are `internal` to `PoloData`. Only domain structs leave it (`PoloStore` hands out repositories, not contexts).
- The apps contain no Data or Domain code.
- Nothing depends on an app.
- DEBUG-only helpers in the package are compiled out with `#if DEBUG` (`UITestLaunch`, `PoloData/Persistence/UITestLaunch.swift:1`).

## Decisions & trade-offs

- **One package, many targets** instead of several packages. It is simple to version and edit, and access levels still enforce the boundaries. Trade-off: one `Package.swift` to coordinate.
- **One umbrella product** instead of one product per module. The Xcode project links once, and individual imports keep the dependencies honest inside source files. Trade-off: an app can import a module it shouldn't. Review catches that; the linker doesn't.
- **The mock server is a module, not test code.** Both apps run it in-process, and tests use it for integration. It depends on `PoloData` for the shared `package` DTOs.
- **Keychain tests live in the app test targets.** Unhosted SPM tests have no Keychain entitlement (`errSecMissingEntitlement`, -34018) (`PoloGuardTests/Keychain/KeychainValueStoreTests.swift:5`).

## Gotchas we hit

- The project-level PoloKit scheme has no test action. Package tests run with `xcodebuild test` from `Packages/PoloKit` (or `swift test` where the platform allows).
- Keychain access in SPM tests fails with -34018. Those tests were moved into a hosted app test target.
- Xcode "synchronized folders" add every file inside an app folder to the target, so `.apns` push fixtures ended up bundled into the app. They were moved to `Tools/push/`. `Info.plist` had to be excluded from target membership.

## Interview questions

1. **Why modularize a small app at all?**
   To get boundaries the compiler enforces. A layer can't reach into another layer it doesn't depend on. Modules also enable parallel and incremental builds, and isolated tests that run without a simulator host.

2. **How do you decide module boundaries?**
   By reason to change and by dependency direction:
   - Domain: pure rules.
   - Security: crypto, which is stable and needs heavy testing.
   - Data: infrastructure.
   - MockServer: demo-only backend.
   - Design: UI.
   A module that everything imports should have no dependencies itself.

3. **What is the `package` access modifier?**
   Visible to every module in the same package, invisible to clients of the package. It is ideal for wire DTOs shared by the client and the mock server.

4. **One product per module or one umbrella product?**
   Per-module products let each client link only what it needs, and let the linker enforce it. An umbrella product is simpler for one project with two apps. We chose the umbrella and rely on explicit imports.

5. **How do you keep SwiftData out of the Domain?**
   `@Model` classes are `internal` in `PoloData` and are mapped to domain structs at the store boundary. Repository protocols are declared in the Domain and return domain types.

6. **How do resources work in SwiftPM?**
   Declare them with `.process` or `.copy`. SwiftPM generates `Bundle.module` for the target, so code loads its fixtures with `Bundle.module.url(forResource:withExtension:)`.

7. **Why can't some tests run inside the package?**
   Anything that needs entitlements or a host app, such as the Keychain or certain system services, fails in unhosted test bundles. Those tests go into the app's test target.

8. **How do you avoid circular dependencies between Data and Security?**
   Keep the direction fixed: `PoloData → PoloSecurity → PoloDomain`. When Security needs a domain type it imports Domain. When Data needs crypto it imports Security. Nothing points back.

9. **How do you exclude debug-only code from release in a package?**
   Wrap it in `#if DEBUG`, both in the package and at the call sites. The package's DEBUG flag follows the build configuration of the consuming app.

10. **What are the downsides of a local package compared to an Xcode framework target?**
    Less control over build settings per target. Resources work differently. Some entitlement-dependent tests can't run unhosted. In exchange you get a clean manifest, `package` access and portable `swift test`.
