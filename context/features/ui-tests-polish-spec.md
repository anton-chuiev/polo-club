# UI Tests & Polish — Spec

Backlog row 14. XCUITest smoke flows for both apps and a visual/accessibility pass over every screen with the `swiftui-pro` review, checked on iOS 26 (Liquid Glass) and iOS 18 (material fallback).

## UI test launch

- DEBUG-only `UITestLaunch` (PoloData, `Persistence/UITestLaunch.swift`): the `-uiTesting` launch argument makes `AppContainer.init` erase the app's data before any store opens — every generic-password Keychain item, Application Support (SwiftData store + JSON caches), the temp directory (data export) and the app's `UserDefaults` domain — and sets the mock server's latency to zero
- Lives in PoloKit rather than twice in the apps; compiled out of Release (`#if DEBUG` in the package and at both call sites)
- No system alerts in the flows: the member smoke ticks only `accessControl` (notification permission is asked only with `clubUpdates`); the guard smoke taps "Allow" if the camera prompt appears (runtime-dependent on the simulator)

## Smoke flows (XCTest — XCUITest has no Swift Testing support)

- `PoloGuardUITests.testGuardSignsInScansAValidPassAndSignsOut`: sign-in `main-gate`/`4321` → Demo → "Valid member pass" → ALLOWED → Next scan → scan log has an "Allowed" row → sign-out confirmed → sign-in screen. Covers `AppCoordinator` routing (carry-over from feature 5)
- `PoloMemberUITests.testMemberSignsInConsentsSeesPassAndSignsOut`: OTP `082 000 0001`/`123456` → consent (required only) → Pass QR → Schedule / Updates / Guests tabs → More → sign-out confirmed → sign-in screen
- Selectors are `accessibilityIdentifier`s named `<screen>.<element>` (`signIn.gateId`, `gate.demoMenu`, `scanResult.verdict`, `consent.accessControl`, `pass.qr`, `more.signOut`, …); menu items and tab buttons are found by their visible labels
- Gotchas: an element made with `.accessibilityElement(children: .combine)` isn't an `otherElement` — query it with `descendants(matching: .any)`; a confirmation dialog repeats its trigger's label, so the confirm button is matched by label *and* a different identifier
- Template `*UITestsLaunchTests.swift` deleted (no assertions, run once per UI configuration)
- Pass on iPhone 17 Pro Max (iOS 26.2) and iPhone SE 3 (iOS 18.6)

## Polish (from the `swiftui-pro` review + screenshots of every screen on iOS 26 and 18)

Applied:
- App-wide `.tint(PoloColor.primary)` — tabs, toolbar items and links were system blue
- Gate controls (sync banner, bottom bar, toolbar) forced to the dark color scheme: they sit on the always-dark camera feed; on the iOS 17–18 material their dark text and the gate title were unreadable
- `CategoryTag`: only the icon takes the category colour — brass/amber text on cream was below 4.5:1
- Confirmation dialogs attached to the button that triggers them (gate sign-out, privacy withdrawal/deletion), so iOS 26 animates them from their source
- Hero icons (both sign-ins, announcement header) scale with Dynamic Type via `@ScaledMetric`
- Hygiene: `count(where:)` for the unread badge, Wallet button height from `PoloTapTarget`, single-OK privacy alert reduced to the default button, redundant `style: .continuous` removed (it's the default)

Reviewed and left as is:
- `Tab` API instead of `tabItem` — iOS 18+, the apps support iOS 17
- `Binding(get:set:)` for per-purpose consent toggles — one binding per policy item; a `@State` + `onChange` copy would duplicate the view model's state
- `@Observable` view models without `@MainActor` — the app targets default to MainActor isolation
- `ScanResultView`'s 96 pt verdict icon stays fixed: it fills half the screen already, and scaling it at accessibility sizes would push the details off screen
- Liquid Glass on content cards (`GlassCard`) — reads well on both runtimes after the fixes above; kept as designed in feature 4
- Splitting computed `some View` properties into separate view files (a structural rule of the skill, used throughout the codebase) — deferred, a refactor across most screens
