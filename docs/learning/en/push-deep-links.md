# Push Notifications & Deep Links

## In one paragraph

Club updates reach members as push notifications. A tap, or a `poloclub://` URL, opens the right place in the app. Real remote push needs APNs, which needs a paid developer account. The simulator, however, can receive a push payload directly through `xcrun simctl push`. So the project ships `.apns` fixtures and uses no remote registration. Deep links come from two sources, the URL scheme (`.onOpenURL`) and notification taps (`UNUserNotificationCenterDelegate`). Both become one `DeepLink` value, and `HomeRouter` applies it, or keeps it until Home is on screen.

## How PoloClub uses it

### Push

- **Fixtures** live in `Tools/push/*.apns` (`new-announcement`, `urgent-field-closed`, `match-reminder`, `pass-updated`):
  - `"Simulator Target Bundle"` lets you drag and drop the file onto the simulator;
  - `aps.alert` holds the title and body;
  - the custom key `"deepLink": "poloclub://…"` carries the destination.
- Send one with `xcrun simctl push booted com.antonchuiev.poloclub.polomember Tools/push/new-announcement.apns`, or drag the file onto the simulator.
- **`AppDelegate`** (`PoloMember/App/AppDelegate.swift:8`) is attached with `@UIApplicationDelegateAdaptor`:
  - it **owns the `AppCoordinator`**, so a tap that cold-launches the app reaches it;
  - it sets `UNUserNotificationCenter.current().delegate = self` in `didFinishLaunching`. It must be set before launch finishes, or the launching tap is lost (line 16).
  - `willPresent` (foreground): triggers a feed refresh and returns `[.banner, .list, .sound]`, but only if the member granted `clubUpdates` (line 22).
  - `didReceive` (tap): `DeepLink(notification: userInfo)` → `coordinator.handle(link)` (line 30).
- **Permission**: `NotificationPermission.requestIfConsented` asks `requestAuthorization(options: [.alert, .sound])` **only if the consent includes `clubUpdates`** (`PoloMember/App/NotificationPermission.swift:25`). Withdrawing the consent removes delivered notifications. iOS prompts only while the status is undetermined, so there's no extra status check.
- **No `registerForRemoteNotifications`**: no APNs token, no server-side sender.

### Deep links

- **URL scheme**: `PoloMember/Info.plist` declares `CFBundleURLTypes` with `poloclub`. It's a partial plist, merged with the generated one and excluded from the synchronized folder's target membership.
- **`DeepLink`** (`PoloMember/App/DeepLink.swift:5`) is a `nonisolated` value type:
  - `init?(url:)` accepts `poloclub://pass | schedule | updates | updates/<uuid>`;
  - `init?(notification:)` reads the `deepLink` key;
  - anything unknown → `nil` (ignored, never guessed).
- **`.onOpenURL`** in `ContentView` (`PoloMember/ContentView.swift:36`) → `coordinator.handle(link)` → `router.handle(link)`.
- **`HomeRouter`** (`PoloMember/App/HomeRouter.swift:7`):
  - `handle` opens the link if Home is shown, otherwise it stores it as `pendingLink`;
  - `homeDidAppear()` (from `routeDidChange`) applies the pending link;
  - `reset()` on sign-out drops a link meant for the previous member;
  - opening a link means setting `selectedTab` and `updatesPath = [id]` (type-safe `NavigationStack(path:)`).
- **A linked announcement that isn't cached**: `AnnouncementDestination` refreshes once (`loadIfMissing`), then shows the detail or "Update not found".
- Try it with `xcrun simctl openurl booted poloclub://updates/<id>`. The system asks "Open in PoloMember?" first.

## Decisions & trade-offs

- **`simctl push` only.** Free provisioning has no APNs, and a fake local-notification path would be demo-only code that doesn't exercise the delegate the same way.
- **Pending link instead of dropping links that arrive early.** Cold start from a tap, signed out, or consent pending would otherwise lose the user's intent.
- **Payloads carry no personal data**: "Your pass was updated", not whose. They show on lock screens.
- **Permission tied to consent (POPIA).** Club notifications are their own purpose. No pre-prompt; we ask right after the consent that grants it.
- **`DeepLink` parsing is strict.** Wrong scheme, host or path, or a bad UUID → `nil`. URL input is untrusted.

## Gotchas we hit

1. **Crash: "Call must be made on main thread".**
   - The delegate methods were first written as `nonisolated async`. UIKit calls their completion handlers on the thread where the async method *finishes*, which was off main, so a tap from the background crashed.
   - Fix: keep the delegate methods on the main actor (the default in the app target).
2. **The delegate is set too late.** If it's set after launch finishes, a tap that launched the app is never delivered. Set it in `didFinishLaunchingWithOptions`.
3. **Synchronized folders.** `.apns` files inside `PoloMember/` were bundled into the app, and `Info.plist` was copied as a resource. The fixtures moved to `Tools/push/`, and the plist was excluded from membership.
4. **Lazy tabs.** The Updates badge stayed empty until the tab was opened, so `MainTabView` refreshes the feed on appear.

## Interview questions

1. **How do you test push notifications without a paid account?**
   On the simulator: `xcrun simctl push <device> <bundle-id> payload.apns`, or drag an `.apns` file that contains `"Simulator Target Bundle"`. No APNs token is needed.

2. **What happens to `willPresent` vs `didReceive`?**
   `willPresent` is called when a notification arrives while the app is in the foreground. You return presentation options; by default, nothing is shown. `didReceive` is called when the user interacts with a notification (tap or action), in any app state, including a cold launch.

3. **Where and when must you set `UNUserNotificationCenter.delegate`?**
   Before the app finishes launching, typically in `application(_:didFinishLaunchingWithOptions:)`, on an object that lives as long as the app. Otherwise the response that launched the app is missed.

4. **Why did the `nonisolated async` delegate crash?**
   The async variants are bridged from completion-handler APIs. UIKit runs the completion on the thread where the async function returns. A `nonisolated` function resumes on the global executor, so UIKit ended up doing main-thread-only work off main.

5. **Custom URL scheme vs Universal Links?**
   - A custom scheme is easy, works offline, and is unverified: any app can claim it, and it shows a confirmation prompt.
   - Universal Links use https URLs verified with an `apple-app-site-association` file on your domain. They are secure, fall back to the web, and need a domain plus entitlements.

6. **How do you route a deep link that arrives before the user is signed in?**
   Store it as pending state in the router. Apply it when the destination becomes reachable (Home appears). Drop it on sign-out so it can't leak to another user.

7. **How do you make deep-link handling testable?**
   - Parse into a value type (`DeepLink`) with pure initialisers.
   - Keep navigation state in an `@Observable` router.
   - Unit-test both: parsing for every route plus invalid inputs; the router for tab and path changes and pending behaviour.

8. **What should a push payload contain?**
   The minimum for display plus a destination identifier. No personal data, because it may be shown on a lock screen and passes through Apple's servers. Fetch details in-app after authentication.

9. **When should you ask for notification permission?**
   In context, when the value is clear. Here that's right after the user opts into club updates. Asking at first launch gets denials, and a denied permission can only be changed in Settings.

10. **What would a production push setup add?**
    - `registerForRemoteNotifications`, and sending the device token to the server.
    - Token refresh handling.
    - Topics/categories with actions.
    - Possibly a Notification Service Extension for rich content.
    - Server-side sending through APNs with token-based auth (.p8).

11. **How do you handle a notification for content not yet cached?**
    Navigate to a destination screen that loads by id: refresh once, then show the content or a "not found" state. Don't silently pop back.
