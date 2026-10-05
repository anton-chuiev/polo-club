# SwiftUI Architecture: Clean Architecture + MVVM + Coordinator

## In one paragraph

PoloClub splits the code into three layers:

- **Domain**: entities, business rules and repository protocols, with no frameworks.
- **Data**: networking, persistence, sync and repository implementations.
- **Presentation**: SwiftUI views and `@Observable` view models.

A **Coordinator** per app owns the top-level route and builds every view model. An **`AppContainer`** is the composition root that builds the object graph once per launch. Domain and Data live in the `PoloKit` package. The apps contain only Presentation and composition code. The goal is testable view models, swappable infrastructure (the mock server could be replaced by a real backend with a base URL change) and screens that don't know about each other.

## How PoloClub uses it

### Composition root

- `PoloGuard/App/AppContainer.swift:8` and `PoloMember/App/AppContainer.swift:7` build everything: the `MockServer`, `HTTPAPIClient` + `AuthSession`, the Keychain stores, the repositories, the `SessionFence`, `SyncEngine` and `GateDecision`.
- Each dependency is created once and passed down. There are no singletons in app code.
- The container holds the `MockServer` strongly, because URL sessions hold it weakly (`PoloMember/App/AppContainer.swift:30`).

### Coordinator = route + view model factory

`AppCoordinator` is `@Observable` and owns `private(set) var route`:

- Guard (`PoloGuard/App/AppCoordinator.swift:10`): `.signIn | .gate(gateId:)`.
- Member (`PoloMember/App/AppCoordinator.swift:9`): `.signIn | .consent | .home`.

It exposes `makeXViewModel()` factories. Each factory gives a view model **closures** instead of the container, for example `PassViewModel(refresh:makeCode:wallet:onUnauthorized:)` (`PoloMember/App/AppCoordinator.swift:66`).

Cross-cutting outcomes flow back up through those closures:

- `onUnauthorized` → `signOut()`
- `onSignedIn` → `didSignIn`
- `onAccessWithdrawn` → `accessDidWithdraw`

The root view switches on the route (`PoloMember/ContentView.swift:16`), and `.task(id: coordinator.route)` calls `routeDidChange()`. That starts and stops the guard's sync loop (`PoloGuard/App/AppCoordinator.swift:79`) and revalidates consent on the member side.

### MVVM with `@Observable`

- View models are `@Observable final class`. They are main-actor isolated because the app target defaults to MainActor.
- Each one exposes a single state enum plus a few flags. Examples:
  - `GateViewModel.State` = `.scanning | .verifying | .decided(GateVerdict, isLogged:) | .cannotVerify` (`PoloGuard/Presentation/Gate/GateViewModel.swift:9`)
  - `PassViewModel.Phase` = `.loading | .ready | .noActivePass | .failed` (`PoloMember/Presentation/Pass/PassViewModel.swift:12`)
- Views hold view models as `let` (or `@Bindable` when they need bindings, e.g. `@Bindable var viewModel = viewModel` inside `body`, `PoloMember/Presentation/Updates/UpdatesView.swift:11`).
- **Caches outside observation.** Derived values that change often are kept in `@ObservationIgnored` storage, so the per-second `TimelineView` tick doesn't re-sign the QR (`PassViewModel.swift:45`).
- **Domain → UI mapping in a small testable value type.** `ScanResultContent(state)` (`PoloGuard/Presentation/Gate/ScanResultContent.swift:6`) turns a `GateVerdict` into status chip, title and copy. It is unit-tested; the view only lays it out.

### Use cases only when they orchestrate

- `GateDecision` (`Packages/PoloKit/Sources/PoloDomain/GateDecision.swift:6`) is the only domain use case. It combines the verifier, the revocation repository and the scan log (anti-passback).
- Everything else calls a repository directly from the view model (the project convention).
- `PassVerifying` is a protocol in the Domain (`PoloDomain/PassVerifying.swift:5`), so `GateDecision` can live there while the CryptoKit implementation stays in `PoloSecurity`. This is dependency inversion.

### Navigation

- **Top level**: a route enum in the coordinator. There is no `NavigationStack` for auth/consent/home switches.
- **Inside Home**:
  - a `TabView(selection: $router.selectedTab)` (`PoloMember/Presentation/Home/MainTabView.swift:14`);
  - each tab owns its own `NavigationStack`;
  - Updates uses type-safe path routing: `NavigationStack(path: $router.updatesPath)` + `.navigationDestination(for: UUID.self)` (`UpdatesView.swift:12,26`).
- **`HomeRouter`** (`PoloMember/App/HomeRouter.swift:7`) is the `@Observable` navigation state: selected tab, Updates path, privacy sheet, and a **pending deep link**. A link that arrives while signed out, on the consent screen or during a cold start is kept until `homeDidAppear()`, and dropped by `reset()` on sign-out.

### Design system & Liquid Glass

- `GlassCard` uses `glassEffect(.regular, in:)` on iOS 26, with `.ultraThinMaterial` plus a hairline stroke as the fallback (`Packages/PoloKit/Sources/PoloDesign/Components/GlassCard.swift:24`).
- Tokens: `PoloColor`, `PoloSpacing`, `PoloRadius`, `PoloFont`. Components: `PoloButtonStyle`, `StatusChip`, `GuestBadge`.
- The club tint is applied app-wide with `.tint(PoloColor.primary)` (`PoloMember/PoloMemberApp.swift:20`).

### Platform UI from SwiftUI

UIKit/system controllers are wrapped with `UIViewControllerRepresentable` / `UIViewRepresentable` plus a `Coordinator` delegate:

- `DataScannerView`
- `CaptureScannerView`
- `AddToCalendarSheet`
- `MonthCalendarView` (`UICalendarView`)

Haptics use `.sensoryFeedback(trigger:)` (`PoloGuard/Presentation/Gate/GateView.swift:37`).

## Decisions & trade-offs

- **Closures as view-model dependencies, not repository protocols.**
  - Each view model declares exactly what it needs (`refresh`, `makeCode`, `onUnauthorized`).
  - Tests pass lambdas, and there are no mock classes for every repository.
  - Trade-off: the dependency list is less self-documenting than a protocol.
- **Coordinator builds view models; views don't.** Views stay dumb, and the coordinator is the one place that knows the container. Trade-off: `AppCoordinator` has no unit tests, because routing depends on the concrete container (Keychain, store). It is covered by the XCUITest smoke flows instead.
- **One `UpdatesViewModel` per session**, kept by the coordinator. The tab badge, the feed and notification-triggered refreshes all read the same instance (`AppCoordinator.updatesViewModel()`, `PoloMember/App/AppCoordinator.swift:128`).
- **`DeepLink` lives in the app, not the Domain.** Mapping URLs to tabs is navigation, not a business rule.
- **Kept `tabItem` instead of the iOS 18 `Tab` API**, because the apps support iOS 17.
- **No `@MainActor` on view models**, because the target default already provides it. Writing it would be noise.

## Gotchas we hit

- `TabView` tabs load lazily, so the Updates badge stayed empty until the tab was opened. Fixed by `.task { await updatesViewModel.refresh() }` on the `TabView` (`MainTabView.swift:30`).
- Gate controls over the always-dark camera feed were unreadable on the iOS 17–18 material. They were forced to the dark color scheme.
- Confirmation dialogs are attached to their trigger button, so iOS 26 animates them from the source.
- A `TimelineView(.periodic(by: 1))` re-evaluates the body every second. Without the `@ObservationIgnored` code cache it would re-sign and re-render the QR every second.

## Interview questions

1. **Why put a Coordinator on top of MVVM in SwiftUI?**
   SwiftUI views shouldn't know where they lead or how dependencies are built. The coordinator centralises the top-level flow (sign-in → consent → home) and the creation of view models. Screens stay reusable, and cross-screen reactions (401 → sign out) live in one place.

2. **What lives in the composition root, and why only one?**
   Every concrete object: the API client, the auth session, stores, repositories, services. Building it once, at launch, makes the lifetime and the sharing explicit: one `AuthSession`, one `SessionFence`, one `DeviceKey`. It also avoids hidden singletons.

3. **`@Observable` vs `ObservableObject`: what changes?**
   `@Observable` tracks access per property, so a view re-renders only when a property it read changes. There's no `@Published`, and you hold the object as a plain `let` or `@State`. `@ObservationIgnored` excludes caches. `@Bindable` creates bindings.

4. **When do you add a use case instead of calling a repository directly?**
   When there is orchestration or a business rule across several sources. `GateDecision` combines the verifier, revocations and the scan log, and decides fail-closed. A pass-through use case adds a file and no value.

5. **How do you keep the Domain layer free of CryptoKit while the gate logic lives there?**
   Dependency inversion: the Domain declares `PassVerifying`, `PoloSecurity.PassVerifier` implements it, and the container injects it into `GateDecision`.

6. **How is navigation state modelled for deep links?**
   As data: a `HomeRouter` with `selectedTab`, `updatesPath: [UUID]` and `pendingLink`. A link sets this state. If Home isn't on screen yet, the link waits. Since it's plain state, it is unit-testable without UI.

7. **`NavigationStack(path:)` with `[UUID]` vs a `Route` enum: when to use which?**
   One destination type per stack → a typed array is simplest. Several destination types → a `Hashable` route enum or `NavigationPath`. The Updates stack only ever pushes announcement ids.

8. **How do you show a UIKit controller (VisionKit, EventKitUI) in SwiftUI?**
   `UIViewControllerRepresentable`:
   - `makeUIViewController` creates it;
   - `updateUIViewController` syncs state (start/stop scanning);
   - `dismantleUIViewController` cleans up;
   - a `Coordinator` acts as the delegate and forwards callbacks to closures.

9. **How do you support Liquid Glass and still run on iOS 17?**
   Gate the API with `if #available(iOS 26, *)` inside a `@ViewBuilder` modifier, and provide a material fallback. Never raise the deployment target for a visual.

10. **Why one state enum per view model instead of many booleans?**
    Impossible states become unrepresentable (loading *and* failed). Views switch exhaustively, and tests assert one value.

11. **Where does domain → UI mapping go?**
    Into a small value type next to the view (`ScanResultContent`, `SyncBannerContent`). It is testable without rendering, and the view model stays free of copy and design tokens.

12. **How do you avoid expensive work on every SwiftUI re-render?**
    Cache derived results outside observation, keyed by their inputs (the window index plus the credential for the QR). Keep `body` cheap. Avoid creating `CIContext` or formatters per render.

13. **What's the downside of closure-injected view models?**
    Long initialisers, and less discoverability than protocols. Also, the `[weak self]` captures in the coordinator must be right to avoid retain cycles between the coordinator and the view models it creates.
