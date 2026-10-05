# Feature 13 — Member Privacy

## Goal

Give the member control over their personal data, as POPIA requires and as a production app would: see what they agreed to, change or withdraw consent, get a copy of what the club holds, and delete their account. Also finish the consent policy carried over from feature 8: drop `vehiclePlates` and `photo`, which nothing in the MVP collects.

Out of scope: member profile/KYC (deferred), re-authentication before deletion (a production app would ask for a fresh OTP; here a confirmation dialog stands in), asynchronous export by email, guard-side changes.

## Decisions

1. **Withdrawing consent ≠ deleting the account.** Consent is the legal basis for processing, not the membership itself.
   - Consent history on the server is append-only: every choice, a withdrawal included, is a new record. `GET /members/me/consent` returns the latest.
   - `PUT /members/me/consent` records the member's choice for the current version — any subset of the policy's purposes. A choice without a required purpose is a withdrawal of club access; it is no longer a 422.
   - Server effects of a record without `accessControl`: the member's active pass is revoked, and every guest pass whose visit day hasn't ended is cancelled and revoked — offline guards deny them once they sync revocations.
   - A later record that grants `accessControl` again issues a fresh pass (new id, same validity) to replace the one revoked by the withdrawal. A pass revoked for another reason (James's lost card) is not replaced.
   - App: withdrawing an optional purpose re-records consent and stays on the privacy screen. Withdrawing club access (after a confirmation explaining the consequences) clears the local pass, guests and Wallet flags, deletes the cached consent (there is no accepted consent any more) and routes to the consent screen — from there the member can agree again or sign out.
2. **Policy version 2** without `vehiclePlates`/`photo`. Any policy change is a new version: members with a cached v1 consent open Home offline as before, and are sent to the consent screen once the app sees v2 online. The two cases are removed from `ConsentPurpose`; the seed plate on Thandi is removed (the club no longer holds plates). `Member.vehicles`/`photoURL` stay in the domain for the deferred profile feature.
   - Tolerant reader for records: a `ConsentRecord` (wire DTO and the Keychain copy) drops purposes this client doesn't know, so an old v1 record with `photo` still decodes. A policy with an unknown purpose is still rejected as a whole (the member can't agree to something the app can't show).
3. **Export is built on the server**: `GET /members/me/export`. The club is the source of truth and holds data the device doesn't (consent history, gate scans uploaded by guard devices, cancelled guests). Machine-readable, pretty-printed JSON:
   ```json
   {
     "exportedAt": "…",
     "member": { "id", "fullName", "tier", "phone" },
     "consents": [{ "version", "grantedPurposes", "recordedAt" }],
     "passes": [{ "id", "validFrom", "validUntil", "revoked" }],
     "guests": [{ "id", "guestName", "visitDate", "cancelled" }],
     "gateScans": [{ "id", "passId", "gateId", "scannedAt", "decision" }]
   }
   ```
   The app treats the body as an opaque document: `AccountRepository.exportData()` returns the bytes, which are written to a file and shared via `ShareLink`. The file is personal data: written with complete file protection to a dedicated temp folder, removed when the privacy screen closes and on sign-out.
4. **Deleting the account**: `DELETE /members/me` → 204. The server erases the member, their phone mapping, consents and guest names, revokes their pass and active guest passes, and keeps gate scans — they hold only pass id, gate and time (pseudonymised security record). The deleted member's tokens stop working (401). The app then runs the full sign-out wipe and shows sign-in.
5. **Online only**: change, withdraw, export and delete need the server. Offline shows an error and nothing changes locally; no outbox.
6. **`clubUpdates` withdrawn**: a real club server would stop sending; the mock has no push sender (pushes come from `simctl`). The app removes delivered club notifications when the purpose is withdrawn and doesn't show a foreground banner without the purpose. The iOS permission itself can only be changed in Settings.

## API

| Route | Result |
|---|---|
| `PUT /members/me/consent` | Records any subset of the current version's purposes (409 outdated version, 400 unknown purpose). Withdrawal / re-grant effects above |
| `GET /members/me/export` | 200 export document |
| `DELETE /members/me` | 204; afterwards the member's tokens get 401 |

PoloData: `ConsentRepository.accept` documented as "records the member's choice"; new `AccountRepository` with `exportData() -> Data` and `deleteAccount()`.

## App

- **Entry point**: "Privacy" item in the `MoreMenu` (all tabs) → sheet with `PrivacyView`; presentation state lives in `HomeRouter` (reset on sign-out).
- **`PrivacyView`** (List):
  - *Your consent*: notice version and when it was recorded.
  - *Optional*: a toggle per optional purpose, saved immediately; disabled while saving; an error leaves the toggle as it was.
  - *Your data*: "Download my data" → when ready, a `ShareLink` for `PoloClub-data-<date>.json`.
  - *Club access*: destructive "Withdraw club access" with a confirmation.
  - *Account*: destructive "Delete account" with a confirmation.
- **`PrivacyViewModel`**: takes the policy + latest record loader, `accept`, `exportData`, `deleteAccount`, and coordinator callbacks (`onConsentChanged`, `onAccessWithdrawn`, `onAccountDeleted`, `onPolicyChanged`, `onUnauthorized`). 409 → the policy changed: the coordinator re-checks consent and routes to the consent screen.
- **Coordinator**: `consentDidChange` saves the cache and removes delivered notifications when `clubUpdates` is gone; `accessDidWithdraw` ends the fence generation, clears pass/guests/Wallet and the consent cache, routes to `.consent`; `accountDidDelete` = sign-out wipe. Sign-out also removes export files and delivered notifications.

## Testing

- PoloMockServer: withdrawal revokes the pass and cancels active guests; re-grant issues a fresh pass; lost-card pass isn't replaced; history is append-only; export content (member, consents, passes, guests, scans) and member-only access; delete erases the member (401 after, sign-in impossible) and keeps scans.
- PoloData: `AccountRepository` against stubbed wire JSON (export bytes passed through, 204 delete, errors mapped); `ConsentRecordDTO` and `ConsentRecord` drop unknown purposes; policy v2 fixture.
- PoloMember: `PrivacyViewModel` (load, toggle saves and reverts on error, withdraw, export → file URL, delete, 409, 401, offline); `DataExportFile` (write, protection, remove); notification presentation rule.

## Demo limitations

- Each app runs its own in-process server: a revocation from the member app never reaches PoloGuard, and the member server has no gate scans to export.
- The in-memory server forgets withdrawals, deletions and consents on relaunch — a deleted member can sign in again after a restart.
