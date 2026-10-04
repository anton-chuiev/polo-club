# Feature 10 — Member Schedule & Calendar

## Goal

A Schedule tab in PoloMember with the club's upcoming matches and social events, shown as a list or as a month calendar, readable offline, and with "Add to Calendar" for each event via EventKit.

Announcements with a "Related event" card are feature 11. Guest passes for an event are feature 12.

## What already exists

- `MainTabView` with a single Pass tab. Each tab owns its `NavigationStack` and puts `MoreMenu` in its toolbar (feature 9).
- `APIClient` / `PoloAPI` / `Endpoint` with DTO → domain mapping, `MockServer` routes + JSON fixtures in `PoloMockServer/Resources`.
- The design prompt (`context/design/claude-design-prompts.md` §2.2): segmented "List" / "Calendar". List = upcoming events grouped by date: match cards ("Chukker Cup Semi-final · Field 1 · 14:00", team names with coloured jersey dots) and social events ("Members' Sunday Brunch · Clubhouse"), each with a glass "Add to Calendar" button (`calendar.badge.plus`). Calendar = month grid with dots under days that have events, the selected day in gold, and that day's events below.
- Nothing for events yet: no domain type, no endpoint, no fixture.

## Domain (PoloDomain)

- `ClubEvent`: `id`, `title`, `kind` (`.match(home: Team, away: Team)` / `.social`), `venue`, `start`, `end`. `Team`: `name` + jersey colour as a hex string (the domain doesn't import SwiftUI). Named `ClubEvent` so it doesn't clash with `ScanEvent` or EventKit's `EKEvent`.
- Events aren't personal data: no consent gate, and they can be logged.

## API + mock server

- `PoloAPI.events` → `GET /events` (member auth) → `[ClubEvent]`, upcoming only (`end > now`), sorted by start.
- Fixture `events.json`: 8–10 events. Dates are **offsets from today** (day offset + local time), resolved by the server at load time, so the demo always has upcoming events. Club time zone `Africa/Johannesburg`.
- DTO → domain mapping rejects an event with `end <= start` or an unknown kind (`DTOMappingError`).

## Offline cache

`EventRepository` (PoloData): `cachedEvents()` and `refresh()`. Refresh replaces the cache with the server list (server wins, no merge). Offline or a server error keeps the cache; `.unauthorized` signs out, as in the Pass tab. Storage: a JSON file (decision 1).

## Schedule screen (PoloMember)

`Presentation/Schedule/`: `ScheduleView`, `ScheduleViewModel`, plus small subviews (event card, day list, month calendar).

- Segmented `Picker` "List" / "Calendar".
- List: sections per day ("Today", "Tomorrow", "Sat 11 Oct"). The match card shows both teams with jersey dots; the social card shows the venue. Events that have already ended drop out on the next refresh, not live.
- Calendar: month view with a dot under days that have events; tapping a day lists its events below. `UICalendarView` (decision 3).
- Times are shown in the club time zone (decision 4).
- States: loading (no cache, first fetch), ready, empty ("No upcoming events"), unavailable (no cache + error, with retry). An offline notice when showing the cache after `.offline`, like the Pass tab.
- `now` and the calendar/time zone are injected into the view model, so grouping and "Today" are tested without the clock.

## Add to Calendar (EventKit)

- `CalendarService` protocol in the app (like `WalletService`), with an EventKit implementation and a fake for tests.
- An event that was added shows "Added" instead of the button. Flag per event id in `UserDefaults` (not personal data), cleared on sign-out, like the Wallet flags.
- Access model: the system `EKEventEditViewController` sheet, no permission prompt (decision 2).
- The `EKEvent` gets title, venue as `location`, start/end and the club time zone. A note with the club's name; no alarms.
- APIs are checked with Apple docs (context7 / apple-doc MCP) at `start`.

## Navigation

`MainTabView` gets a second tab "Schedule" (`calendar`) with its own `NavigationStack` and `MoreMenu`. No event detail screen (not in the design).

## Privacy

Nothing personal is shown or stored. EventKit permission (if any) is asked only when the member taps "Add to Calendar", never on launch.

## Tests (Swift Testing)

- Mock server: `/events` returns only upcoming events, sorted; fixture offsets resolve against an injected date; 401 without a token.
- DTO mapping: match vs social; `end <= start` and an unknown kind are rejected.
- `EventRepository`: refresh caches; offline keeps the cache; a new server list replaces the old one (stubbed `APIClient` with real wire JSON).
- `ScheduleViewModel`: grouping by day in the club time zone (an event at 23:30 SAST stays on its day), "Today"/"Tomorrow" titles, days-with-events for the calendar, selected day → its events, states (loading / empty / unavailable / offline notice), retry, `.unauthorized` → sign-out, `.cancelled` ignored.
- Add to Calendar: added flag set only after a save (not on cancel); the `EKEvent` draft (title, location, dates, time zone, notes).

## Done when

- Thandi opens Schedule → upcoming events grouped by day; Calendar mode shows dots and the selected day's events.
- Airplane mode → relaunch → the schedule still shows from the cache, with the offline notice.
- "Add to Calendar" puts the event in the iOS Calendar (simulator) with the right local time; the card shows "Added".
- Sign-out clears the cache and the added flags.
- `xcodebuild test` passes for PoloKit and both app schemes.

## Decisions (settled before `start`)

1. **Cache storage:** a JSON file behind a small `ValueStore` in PoloData (Application Support). Events aren't personal data, the list is replaced whole and never queried — SwiftData would add a `ModelContainer` and a schema to PoloMember for nothing.
2. **EventKit access:** `EKEventEditViewController`, prefilled, presented from SwiftUI via `UIViewControllerRepresentable`. On iOS 17+ it needs no calendar permission; the member confirms or edits the entry. "Added" is set only when the sheet ends with `.saved`. The denied-access alert stays only if the API turns out to need access in some case (checked at `start`).
3. **Month calendar:** `UICalendarView` in a `UIViewRepresentable`, decorations under days with events, single-date selection tinted with the club gold.
4. **Time zone:** times are shown in the club time zone (`Africa/Johannesburg`); the calendar entry carries that time zone so iOS Calendar converts it.

## Implementation notes (decided while building)

- EventKit checked against Apple's docs ("Accessing Calendar using EventKit and EventKitUI"): since iOS 17 `EKEventEditViewController` saves without app-level access and runs out of process — no `NSCalendars…UsageDescription`, no `requestAccess`, so no denied-access alert. The app only learns saved vs cancelled.
- `ValueStore` protocol + `FileValueStore` (PoloData, Application Support, atomic writes) next to the Keychain's `SecureValueStore`; `EventRepository` takes `any ValueStore<[ClubEvent]>`. Tests use a real `FileValueStore` in a temp directory.
- `ClubEvent.clubTimeZone` (`Africa/Johannesburg`) lives in PoloDomain: the mock server places fixtures in it, the view model groups by it, the calendar entry carries it.
- Mock server: `MockServer(now:)` filters `/events` (`end > now`); `events.json` holds `dayOffset` + `startTime` + `durationMinutes`, resolved by `MockSeed.loadFixtures(today:)`. One past event (offset −1) shows the filter. Titles avoid weekday names — offsets land on any weekday.
- `ScheduleViewModel` keeps the full server list and filters ended events when read, so a stale offline cache doesn't show past events. Selected day, grouping and "Today"/"Tomorrow" all use the injected `now` and the club calendar.
- `CalendarService` = the `EKEventStore` the sheet saves through + "added" flags in `UserDefaults`; `EKEvent.draft(for:in:)` is the pure mapping. Sign-out clears the cache and the flags.
- "Add to Calendar" stays a compact caption-size `.bordered` button (~29 pt tall): a 50 pt tap target was tried after review and rejected as too heavy for the card — a deliberate trade-off against the 44 pt guideline.
- Views: `ScheduleView` (segmented picker, states, sheet) → `ScheduleListView` / `ScheduleCalendarView`; `MonthCalendarView` wraps `UICalendarView` (decorations reloaded only for changed days, `sizeThatFits` so it doesn't collapse in a `ScrollView`, past days not selectable); `AddToCalendarSheet` wraps `EKEventEditViewController`.

## Findings / follow-ups

- **Sign-out during a refresh can re-write a cache.** `EventRepository.refresh()` saves the server's answer after the request returns; if the member signs out while it's in flight, the save lands after `clear()` and the cached schedule survives sign-out. Harmless here — the schedule is club-wide, not personal. `PassRepository` (feature 9) has the same race, and there the Keychain cache holds the member's name and credential, so a fix belongs there: e.g. a sign-out generation checked before saving, or cancelling in-flight refreshes on sign-out. Left for a follow-up fix, not changed in this feature.
