# Coding Standards


### Platform
- iOS 17.0 minimum, Swift 6 language mode, Xcode 26
- Liquid Glass only behind `if #available(iOS 26, *)`, with a material fallback (`.ultraThinMaterial`) — never drop iOS 17 support for a visual
- New system APIs (DataScanner, EventKit full/write access, etc.) get availability checks and a graceful fallback

### Swift Style
- Use Swift 6 strict concurrency
- Prefer `@Observable` over `ObservableObject`
- Use `async/await` for all async operations
- Follow Apple's Swift API Design Guidelines
- Use `guard` for early exits
- Prefer value types (structs) over reference types (classes)

### SwiftUI Patterns
- Extract views when they exceed 100 lines
- Use `@State` for local view state only
- Use `@Environment` for dependency injection
- Prefer `NavigationStack` over deprecated `NavigationView`
- Use `@Bindable` for bindings to @Observable objects

### Navigation Pattern
```swift
// Use NavigationStack with type-safe routing
enum Route: Hashable {
    case detail(Item)
    case settings
}

NavigationStack(path: $router.path) {
    ContentView()
        .navigationDestination(for: Route.self) { route in
            // Handle routing
        }
}
```

### Error Handling

```
// Always use typed errors
enum AppError: LocalizedError {
    case networkError(underlying: Error)
    case validationError(message: String)
    
    var errorDescription: String? {
        switch self {
        case .networkError(let error): return error.localizedDescription
        case .validationError(let msg): return msg
        }
    }
}
```

## Testing Requirements

- Unit tests for all ViewModels
- UI tests for critical user flows
- Use Swift Testing framework (`@Test`, `#expect`)
- Minimum 80% code coverage for business logic

## Modules

- Shared code lives in the local package `Packages/PoloKit` (one library product per module); apps contain only presentation + composition root
- Module dependencies point one way: `PoloDesign`/`PoloData` → `PoloDomain`; nothing depends on an app
- Public API of a module is explicit (`public`); keep the rest `internal`
- SwiftData `@Model` types never leave `PoloData` — map to domain structs

## Privacy & Security (POPIA)

- Never log personal data (ID numbers, plates, names, photos, tokens)
- Personal data is collected only after a recorded consent of the current version
- Signing keys and secrets are fixtures for the demo only — mark them clearly as such

## DO NOT

- Write UITests during scaffolding phase
- Use deprecated APIs (UIKit when SwiftUI suffices)
- Create massive monolithic views
- Use force unwrapping (`!`) without justification
- Ignore Swift 6 concurrency warnings


## Code Quality

- No commented-out code unless specified
- No unused imports or variables
- Keep functions under 50 lines when possible
