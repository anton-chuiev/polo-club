# EventKit & Calendar

## In one paragraph

Members can add a club match or social event to their calendar. Since iOS 17, EventKit has three levels of access: none, write-only, and full. Apple's `EKEventEditViewController` from EventKitUI **runs out of process and needs no calendar permission at all**: the user sees the system "New Event" sheet, prefilled, and saves it themselves. PoloClub uses exactly that. The app never asks for calendar access, never reads the user's calendars, and only learns whether the member saved or cancelled.

## How PoloClub uses it

- **`CalendarService`** protocol (`PoloMember/App/CalendarService.swift:8`): `eventStore`, `contains(eventId:)`, `markAdded(eventId:)`, `removeAll()`.
  - `EventKitCalendarService` keeps one `EKEventStore` and stores the "added" club event ids in `UserDefaults` (`PoloMember/App/CalendarService.swift:18`).
- **`EKEvent.draft(for:in:)`** (`PoloMember/App/CalendarService.swift:47`) is a pure mapping from `ClubEvent`:
  - title, location (venue), start/end;
  - **`timeZone = ClubEvent.clubTimeZone`** (`Africa/Johannesburg`);
  - notes like "Home vs Away · Polo Club".
  - It is unit-tested (`PoloMemberTests/App/CalendarDraftTests.swift`).
- **`AddToCalendarSheet`** (`PoloMember/Presentation/Schedule/AddToCalendarSheet.swift:8`) is a `UIViewControllerRepresentable`:
  - it creates an `EKEventEditViewController`, sets `eventStore` and `event`, and makes its `Coordinator` the `editViewDelegate`;
  - `eventEditViewController(_:didCompleteWith:)` → `onFinish(action == .saved)`.
- It is presented with `.sheet(item: $viewModel.eventToAdd)` from both Schedule and the Updates detail ("Related event"), e.g. `PoloMember/Presentation/Updates/UpdatesView.swift:34`.
- The "Added" badge is a local flag, set only on `.saved`, and cleared on sign-out.
- **Club time zone everywhere**: `Calendar.club` (Gregorian in `Africa/Johannesburg`, `PoloDomain/Sponsorship.swift:83`) is used for grouping by day, "Today/Tomorrow", the month calendar and the calendar entry. A member abroad sees club times and gets a correct calendar entry.
- The month view is `UICalendarView` in a `UIViewRepresentable` (`MonthCalendarView.swift`), with decorations under days that have events.

## Decisions & trade-offs

- **No permission is better than a permission.** Write-only access (`requestWriteOnlyAccessToEvents`) would add a prompt and an `NSCalendarsWriteOnlyAccessUsageDescription` for nothing, because the system sheet does the job. Full access would be a privacy overreach (POPIA minimality).
- **Trade-off: the app can't verify the event still exists.** If the member deletes it in Calendar, the app still says "Added". That is acceptable for a convenience flag.
- **The entry carries the club time zone.** iOS Calendar converts it for the device's zone, so the match at 15:00 Johannesburg shows correctly elsewhere.
- **A compact "Add to Calendar" button** (~29 pt tall) on cards. It was a deliberate trade-off against the 44 pt guideline, after a 50 pt version looked too heavy.

## Gotchas we hit

- Older tutorials call `requestAccess(to: .event)`, which is deprecated in iOS 17. With the edit controller, no request is needed at all. Checked against Apple's "Accessing Calendar using EventKit and EventKitUI".
- `UICalendarView` inside a `ScrollView` collapsed to zero height until it got `sizeThatFits`.
- Ended events are filtered when the cache is read, not only on the server, so a stale offline cache never shows past matches.

## Interview questions

1. **What changed in EventKit permissions in iOS 17?**
   There are now three levels: no access, write-only (`requestWriteOnlyAccessToEvents`) and full (`requestFullAccessToEvents`), each with its own usage-description key. The old `requestAccess(to:)` is deprecated.

2. **How can an app add an event without any calendar permission?**
   Present `EKEventEditViewController` with a prefilled `EKEvent`. Since iOS 17 it runs out of process, the user saves it explicitly, and the app gets only the completion action.

3. **When would you need write-only or full access?**
   Write-only: you create events silently, e.g. a bulk "add all fixtures" without a sheet. Full: you read the user's calendars, e.g. conflict detection or showing their events in-app.

4. **How do you handle time zones for events?**
   Store instants as `Date`, which is absolute. Display them and group by day in a defined zone (the club's). Set `EKEvent.timeZone` so Calendar shows the correct wall-clock time. Inject the calendar or zone in tests.

5. **How do you present `EKEventEditViewController` from SwiftUI?**
   A `UIViewControllerRepresentable` whose coordinator conforms to `EKEventEditViewDelegate`. Present it with `.sheet(item:)` and dismiss it in the completion callback.

6. **How do you know whether the user saved the event?**
   `didCompleteWith action: EKEventEditViewAction` is `.saved`, `.canceled` or `.deleted`. The app can't see later edits without read access.

7. **Why is "Added" stored locally rather than queried?**
   Querying would require full access. A local flag set on `.saved` is enough for the UI and keeps the app permission-free.

8. **What's `EKEventStore`, and how many should you create?**
   It is the connection to the Calendar database, and it's expensive. Create one and reuse it (here: one per `CalendarService`).

9. **How would you test calendar logic?**
   Keep the mapping pure (`EKEvent.draft(for:in:)`) and test its fields and time zone. Put the store and flags behind a protocol with a fake. Don't unit-test the system sheet.

10. **What privacy principle drove this design?**
    Data minimisation: don't request access you don't need. The system UI lets the user stay in control, and the app never sees their calendar.
