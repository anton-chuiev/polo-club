# Feature 11 — Member Updates, Push & Deep Links

## Goal

An Updates tab in PoloMember with the club's announcements (feed + detail, readable offline, unread dots), push notifications delivered to the simulator with `xcrun simctl push` and `.apns` fixtures, and `poloclub://` deep links that open the right tab or announcement — from a notification tap or from `simctl openurl`.

Guest passes are feature 12. Withdrawing the `clubUpdates` consent (and what it does to notifications) is feature 13.

## What already exists

- `MainTabView` with Pass and Schedule tabs, each with its own `NavigationStack` and `MoreMenu` (features 9–10).
- `EventRepository` + `FileValueStore` (non-personal JSON cache, server wins) — the pattern to copy for announcements.
- `CalendarService` (EventKit sheet + "added" flags) — reused by the "Related event" card.
- `ConsentPurpose.clubUpdates` (optional, "Notifications about matches, events and club news") — recorded by feature 7, gates nothing yet.
- The design prompt (`context/design/claude-design-prompts.md` §2.3): feed of glass cards (title, 2-line preview, time ago, category tag Match / Facilities / Members / Urgent), a pinned amber "Urgent: Field 2 closed due to rain" card at the top, unread dot. Detail: hero image, title, date, body, "Related event" card with Add to Calendar.
- No URL scheme, no notification code, no `AppDelegate`.

## Domain (PoloDomain)

- `Announcement`: `id`, `title`, `body`, `category` (`.match` / `.facilities` / `.members` / `.urgent`), `publishedAt`, `isPinned`, `relatedEventId: String?`.
- `DeepLink` (pure, testable): `.pass`, `.schedule`, `.updates`, `.announcement(id)`; `init?(url:)` for `poloclub://…` and `init?(notification userInfo:)` for the push payload. Unknown hosts/paths → `nil` (ignored, never a crash).
- Announcements aren't personal data: no consent gate on the feed, can be logged.

## API + mock server

- `PoloAPI.announcements` → `GET /announcements` (member auth) → `[Announcement]`, newest first.
- Fixture `announcements.json`: ~6 items, `publishedAt` as **offsets from now** (minutes/hours ago, like `events.json`), one pinned urgent, two with a `relatedEventId` pointing at `events.json` ids.
- DTO → domain mapping rejects an unknown category (`DTOMappingError`).

## Offline cache

`AnnouncementRepository` (PoloData): `cachedAnnouncements()` / `refresh()` / `clear()`, same rules as `EventRepository` (file cache, server wins, offline keeps the cache, `.unauthorized` signs out).

## Updates screen (PoloMember)

`Presentation/Updates/`: `UpdatesView`, `UpdatesViewModel`, `AnnouncementCardView`, `AnnouncementDetailView`.

- Feed: pinned first, then newest first. Card = category tag, title, 2-line preview, relative time ("2 h ago", from injected `now`), unread dot. Urgent cards use the amber status colour.
- Detail: header (decision 4), title, date in the club time zone, body; a "Related event" card when `relatedEventId` matches a cached event, with the Schedule tab's Add to Calendar.
- Read state: opening the detail marks it read (decision 3). Tab badge = unread count.
- States as Schedule: loading / ready / empty / unavailable + retry / offline notice; pull to refresh.

## Push notifications

- Permission: asked **only if the member granted `clubUpdates`**, right after consent is accepted (or on launch to Home with such a consent, if not yet determined). Never asked otherwise (decision 2).
- `UNUserNotificationCenterDelegate` via `@UIApplicationDelegateAdaptor`: show a banner in the foreground (and refresh the feed); a tap turns the payload into a `DeepLink`.
- Fixtures `PoloMember/Push/*.apns` (bundle id `com.antonchuiev.poloclub.polomember`): new announcement, urgent closure, match reminder → schedule, pass revoked → pass. Custom key `"deepLink": "poloclub://…"`. Usage documented in the spec / `docs`: `xcrun simctl push booted <bundle-id> <file>.apns` or drag-and-drop onto the simulator.
- No remote registration (`registerForRemoteNotifications`) — needs a paid account; `simctl push` doesn't need it (decision 1).

## Deep links

- `CFBundleURLTypes` with scheme `poloclub` on PoloMember (`INFOPLIST_KEY_…` / Info.plist).
- Routes: `poloclub://pass`, `poloclub://schedule`, `poloclub://updates`, `poloclub://updates/<id>`.
- `.onOpenURL` + notification tap → `AppCoordinator.handle(_ link: DeepLink)`. Home: select the tab (the `TabView` gets a `selection`), push the detail for an announcement (refresh first if the id isn't cached; still missing → stay on the feed). Not signed in / consent pending: keep the link as **pending** and apply it once the route reaches `.home`; sign-out drops it.

## Privacy

Feed content isn't personal. Payloads never contain personal data (no names, no pass ids — "your pass was updated", not whose). Notification permission is tied to the `clubUpdates` consent. Read flags in `UserDefaults`, cleared on sign-out with the cache.

## Tests (Swift Testing)

- Mock server: `/announcements` newest first, offsets resolved against an injected date, 401 without a token.
- DTO mapping: categories, related event id, unknown category rejected.
- `AnnouncementRepository`: refresh caches; offline keeps the cache; server list replaces it.
- `DeepLink`: every route from URL and from a payload; unknown scheme/host/path and malformed payload → `nil`.
- `UpdatesViewModel`: ordering (pinned first), relative time from injected `now`, unread count, mark read, related event lookup, states, retry, `.unauthorized` → sign-out.
- Coordinator deep-link handling: tab selection, announcement id, pending link applied after sign-in + consent, dropped on sign-out (extracted into a small testable type if the coordinator resists).
- Permission gating: asked only with `clubUpdates` granted (fake notification-authorization seam).

## Done when

- Updates tab shows the feed with the pinned urgent card, unread dots and a tab badge; detail marks read and shows the related event with Add to Calendar.
- Airplane mode → relaunch → feed from cache with the offline notice.
- Member who granted `clubUpdates` gets the permission prompt after consent; one who didn't never does.
- `xcrun simctl push` of each fixture shows a banner (app in foreground and background); tapping opens the right screen, also from a cold start and while signed out (after sign-in).
- `xcrun simctl openurl booted poloclub://updates/<id>` opens that announcement.
- Sign-out clears the cache, read flags and any pending link.
- `xcrun simctl` flows checked by hand; `xcodebuild test` passes for PoloKit and both app schemes.

## Decisions (settled before `start`)

1. **Push transport:** `simctl push` only (simulator). No DEBUG local-notification path for the physical iPhone — free provisioning has no APNs, and the demo of push runs in the simulator.
2. **Permission timing:** right after consent, only with `clubUpdates` granted; no pre-prompt card.
3. **Read state:** local `UserDefaults` set of ids (not personal, per device), cleared on sign-out.
4. **Hero image:** a category-coloured header with an SF Symbol; no image assets or URLs.
5. **"New" announcement in push:** fixtures point at ids already in `announcements.json`; no DEBUG "Publish announcement".

## Implementation notes (decided while building)

- `DeepLink` lives in the app (`PoloMember/App/`), not in PoloDomain as first drafted: it maps URLs onto app tabs, which is navigation, not a domain rule. It's a `nonisolated` value type, so tests and any context can parse links.
- `HomeRouter` (`@Observable`) holds the selected tab, the Updates stack (`[UUID]`) and a pending link; the coordinator calls `homeDidAppear` / `homeDidDisappear` from `routeDidChange` and `reset` on sign-out. This is the testable part of deep-link routing; `AppCoordinator` only forwards to it.
- `AppDelegate` (via `@UIApplicationDelegateAdaptor`) owns the `AppCoordinator`, so a notification tap that cold-launches the app reaches it; the delegate is set in `didFinishLaunching`. Delegate methods are main-actor isolated (inferred `@MainActor` conformance): `nonisolated async` versions finished off the main thread, UIKit then ran the completion handler there and a tap from the background crashed with "Call must be made on main thread" (found by hand). A foreground notification shows a banner and refreshes the feed without holding the banner back.
- The Updates view model is one per session, kept by the coordinator (`updatesViewModel()`), because the tab badge, the feed and notification refreshes all read the same instance. `MainTabView` refreshes it on appear — tabs load lazily, so otherwise the badge stays empty until Updates is opened.
- A linked announcement that isn't cached is resolved by `AnnouncementDestination`: it refreshes once (`loadIfMissing`), then shows the detail or "Update not found" on the pushed screen (rather than popping back to the feed).
- Related event: looked up in the Schedule tab's cache (`EventRepository.cachedEvents()`), ended events excluded; the card is the Schedule's `EventCardView` with the same `CalendarService`.
- Permission: `NotificationPermission.requestIfConsented` runs each time Home appears; iOS prompts only while the status is undetermined, so no extra status check. Options `.alert` + `.sound`, no app-icon badge.
- URL scheme: `PoloMember/Info.plist` holds only `CFBundleURLTypes` (`INFOPLIST_FILE`, merged with the generated plist); it's excluded from the synchronized folder's target membership, or it would be copied as a resource.
- Push fixtures moved to `Tools/push/` (with a README): inside `PoloMember/` the synchronized folder would bundle them into the app. They carry `Simulator Target Bundle`, so drag-and-drop works too.
- `simctl openurl` on a running simulator shows the system "Open in PoloMember?" confirmation first.
