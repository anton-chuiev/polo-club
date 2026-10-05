# Feature 12 — Member Sponsorship

## Goal

A member sponsors a guest: enters the guest's name and a visit date, and the club issues a guest pass valid on that club day only, within a limit of 4 guests per month. The guest arrives with the sponsor, who shows the guest's rotating QR from their own phone. The sponsor can cancel an upcoming guest pass, which revokes it and frees the slot.

Slim scope, agreed on 2026-10-05: invite links and a guest's own app, Wallet for guest passes, a static shareable QR and guest ID/plate collection are out. Withdrawing consent, data export and account deletion are feature 13.

## What already exists

- `PassKind.guest(sponsorId:)` (PoloDomain) and the `k` / `sid` claims in `CredentialClaims` (PoloSecurity). The verifier already checks `validFrom` / `validUntil` and revocations, so "a guest pass is valid only on its date" holds with no guard-side change.
- PoloGuard's result screen labels a guest pass "Guest pass" (`ScanResultContent`).
- `PassRepository` + `PassPresenter`: the device key in the Keychain (`ThisDeviceOnly`), the credential cached offline, a rotating QR every 30 s. `PassViewModel` / `ReadyPassView` / `PassCodeView` handle the countdown and the QR.
- `MockServer`: `passes`, append-only `revocations` with a cursor, `revoke(passId:)`. `/passes/credential` returns only the member's own `.member` pass.
- `SessionFence` (PoloData) guards cache writes against sign-out.
- `announcements.json` already promises "up to four guests a month; your guest gets a pass that is valid on the visit date only".
- The design prompt (`context/design/claude-design-prompts.md` §2.5): a "Guests" tab with "Guest passes this month: 2 of 4 used" and a gold progress ring, a guest list (name, visit date, chip Upcoming / Used / Expired, tap to show the QR), and a "Sponsor a guest" sheet. It also has a GUEST variant of ALLOW on the guard (§3.2): a gold badge, "Sponsored by …" and the visit date.

## Domain (PoloDomain)

- `Sponsorship`: `id`, `guestName`, `pass: Pass` (kind `.guest(sponsorId:)`, `memberId` = a server-generated guest id); `visitDate` = `pass.validFrom`; `status(at:)` → `.upcoming` / `.today` / `.past`, derived from the pass's validity. A cancelled guest is simply gone from the list.
- `SponsorshipPolicy` (`.club`: limit 4, horizon 60 days): `bookableDays`, `isBookable`, `used(by:inMonthOf:)`, `remaining(after:inMonthOf:)`, `canCancel` — shared by the mock server and the app.
- `Calendar.club`: Gregorian in `Africa/Johannesburg` (as in Schedule); the pass is valid from 00:00 to 24:00 of the visit day.

## API + mock server

- `GET /sponsorships` → the member's guests (today and upcoming, plus recent ones for the list) + the allowance for the current month.
- `POST /sponsorships` `{guestName, visitDate, devicePublicKey}` → a sponsorship + a guest credential bound to the sponsor's device key.
  - `422 invalid_visit_date`: in the past or beyond the horizon (60 days).
  - `409 limit_reached`: 4 non-cancelled guest passes already exist in the month of the visit date.
  - `422 invalid_guest_name`: empty or too long after trimming.
- `DELETE /sponsorships/{id}` → revokes the guest pass (it goes to `revocations`, so the guard receives it on sync) and frees the slot. A pass already used or expired → `409`.
- `GET /sponsorships` takes the device key too (as a header or query) and returns each active guest's credential, so a fresh install or a cleared cache can re-fetch them (decision 4).
- DTO → domain mapping rejects an unknown status or a malformed date (`DTOMappingError`).

## Data (PoloData)

- `SponsorshipRepository`: `cached()`, `refresh()`, `sponsor(name:date:)`, `cancel(id:)`, `clear()`.
- Cache: the list plus guest credentials. This is personal data (guest names), so it goes to the Keychain, like `PassRepository`, not a `ValueStore` (decision 5). Writes go through `SessionFence`; sign-out clears it.
- Offline: `refresh` keeps the cache; `sponsor` and `cancel` need the network (no outbox: the limit is checked by the server). `.unauthorized` signs out.
- QR for a guest: the same `PassPresenter` with the shared device key and the guest credential.

## Presentation (PoloMember)

`Presentation/Guests/`: `GuestsView`, `GuestsViewModel`, `SponsorGuestSheet`, `GuestPassView` (reuses `PassCodeView` and the countdown).

- Header: "2 of 4 guest passes used in October" with a progress ring (`accent`).
- List: name, visit date, status chip (`StatusChip`). Tapping a guest pushes their pass with the rotating QR, active only on the visit day. Before the day it shows "Valid on Sat 12 Oct". Swipe or a button cancels an upcoming guest, with confirmation.
- "Sponsor a guest" (`poloSecondary` / `poloPrimary`) opens a sheet: full name, a date picker from today to 60 days ahead, and "Create guest pass". When the limit is reached, the button is disabled and a hint explains why.
- States as on the other tabs: loading / ready / empty ("No guests yet") / unavailable + retry / offline notice; pull to refresh.

## Privacy

- Collected about a guest: the name only, used in the sponsor's app only; the gate sees no names (decision 3). No ID, plate or phone: the guard has no use for them in the MVP, and POPIA minimality applies.
- The guest's name is never logged and never goes into push payloads.
- Sign-out clears the guest list and credentials.

## Tests (Swift Testing)

- Mock server: create within the limit; the 5th in the month → 409, while another month still works; a past date or one beyond the horizon → 422; cancel → the pass is in `revocations` and the slot is free; cancelling another member's guest → 404; 401 without a token.
- The guest credential verifies with `PassVerifier`: allow on the visit day, `notYetValid` the day before, `expired` the day after, `revoked` after cancel. Day boundaries are in the club time zone.
- DTO mapping: statuses, dates, an unknown status rejected.
- `SponsorshipRepository`: refresh caches; offline keeps the cache; sponsor/cancel update the cache; a refresh outliving sign-out doesn't write (fence); server error codes → typed errors.
- `GuestsViewModel`: the allowance text, form validation (empty name, date range), limit reached → disabled, create → list updated, cancel → removed, offline notice, `.unauthorized` → sign-out. Time comes from an injected `now`.

## Done when

- The Guests tab shows the allowance and the list. Sponsoring a guest adds them, and the 5th in a month is refused with a clear message.
- On the visit day the guest's QR rotates every 30 s. Before it, the screen says when the pass becomes valid.
- Airplane mode → relaunch → the guest list and today's guest QR still work.
- PoloGuard: a guest QR scanned on its day → ALLOW with a gold GUEST badge and the visit date. The verification path is checked with `DemoScanGenerator` or a guest scenario, since the apps' mock servers are separate.
- Cancel removes the guest and frees a slot. Sign-out clears everything.
- `xcodebuild test` passes for PoloKit and both app schemes.

## Decisions (settled before `start`)

1. **Placement:** a separate **Guests** tab (as in the design prompt §2.5), not a "Me / Guest" switch on the Pass tab. The list, allowance and cancel need their own screen; the Pass tab stays about the member.
2. **Guest data:** the name only, plus the visit date. No ID/passport, plate or "My guest agreed" checkbox: nothing in the MVP uses them (the same reason `member-profile` was deferred), and a third party's ID would need its own consent story.
3. **Guard GUEST variant:** on the existing ALLOW screen, a gold GUEST badge and the visit date, both from the claims. No "Sponsored by <name>": that would put the sponsor's name in the credential (a wire-format change, personal data in the QR). Presentation only, no verifier change.
4. **Guest credentials:** returned by both `POST /sponsorships` and `GET /sponsorships` (for the device key in the request); the cache is overwritten from the server (server wins, like the member pass).
5. **Cache location:** the Keychain, as a single JSON item: guest names are personal data.
6. **Limit counting:** by the month of the visit date, counting non-cancelled passes. Cancel is allowed only before the visit day, so a used pass never frees a slot.

## Implementation notes (decided while building)

- **Shared `DeviceKey`** (PoloData): the member's pass and the guest passes are bound to one device key. `PassRepository` used to create the key itself; it now takes a `DeviceKey` that creates it under an `OSAllocatedUnfairLock`, so two first refreshes running at once (Pass and Guests tabs) can't each create a key and orphan one credential. `PassRepository.clear()` still deletes the key; `SponsorshipRepository.clear()` only drops the guests.
- **No visit date on the wire list:** a sponsorship DTO is `{id, guestName, credential}`. The visit day and validity come from the club-signed credential, which the app verifies (issuer + `.guest` kind) before showing anything; `POST` sends the day as `yyyy-MM-dd` in club time (`ClubDay`).
- **Device key in `GET /sponsorships`** travels as a hex `deviceKey` query item (no `+`, `/`, `=` to escape). The list covers non-cancelled guests from the start of the current club month, which is also what the month's allowance is counted from on the client.
- **Statuses:** Upcoming / Today / Past (`Sponsorship.status(at:)`), not Used / Expired from the design prompt: the server doesn't know whether a guest entered (scans go to the guard's server).
- **Cancel:** `DELETE /sponsorships/{id}` → 204; 409 `visit_started` once the visit day began; 404 (another member's, unknown, already cancelled) is treated by the client as "already gone" and removes the guest locally.
- **Sponsor / cancel update the cache** with the server's answer (server wins) instead of a full refetch; only without a cached list do they fetch the whole list.
- **Client rules mirror the server's** through `SponsorshipPolicy` in PoloDomain (limit 4, horizon 60 days, `Calendar.club`): the form disables "Create pass" and explains a full month before the member submits; the server stays authoritative.
- **Guard:** `ScanResultContent.isGuest` → brass GUEST badge and "Visit date … · arrives with their sponsor" (formatted in club time). `DemoScanGenerator.Scenario.guest` ("Guest pass (today)") in the DEBUG menu.
- Guest QR rotates like the member's (`PassCodeView`, one signature per window cached in `GuestsViewModel`), at full brightness, and only on the visit day.
- Review fixes: the brass GUEST capsule is one `GuestBadge` in PoloDesign, used by both apps; the cancel alert binds to `GuestsViewModel.isShowingCancelError` instead of a `Binding(get:set:)` in the view.

## Known limitations (accepted for the MVP)

- **Refresh vs sponsor race:** if the tab's refresh is still in flight (the mock server's 300 ms latency) when a sponsorship or cancel completes, the refresh's older list can overwrite the screen and the cache. The server has the change, so the next refresh (opening the tab, pull to refresh) shows it. Serialising the repository's operations isn't worth it for the MVP.
- **Shared device key test** (`sharesDeviceKeyWithPass`) checks the invariant "both first requests carry the same key"; without the lock it would fail only sometimes, not deterministically. The lock itself is a few lines; a deterministic race harness would cost more than it protects.
