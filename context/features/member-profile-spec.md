# Feature 8 — Member Profile

> **Status: deferred past the MVP** (2026-10-04). Plates and the SA ID have no consumer while `guard-manual-lookup` is deferred too. Draft kept for when it returns; the open questions are still open.

## Goal

Give the member a profile (KYC) screen: identity and membership details the club holds, plus the personal data the member chose to share in the POPIA consent (feature 7). This feature makes the optional consent purposes actually gate something: a field is editable only when its purpose is granted. It also delivers the versioned last-writer-wins rule for the member profile, deferred from feature 3.

Out of scope: withdrawing consent, data export and account deletion (feature 13); showing the photo on the pass (feature 9); guard-side plate lookup (backlog "After the MVP").

## Why it's in the demo

- The consent screen from feature 7 is hollow without it: today the optional purposes (`vehiclePlates`, `photo`) gate nothing. This is where "collected only after consent" becomes visible.
- It is the only place the project shows versioned last-writer-wins conflict resolution (listed in the domain rules, deferred twice).
- Profile/KYC is one of the eight member screens in the project overview.
- Downstream use: the photo is shown on the member's pass card (feature 9) — the guard compares it with the person at the gate. Plates have no consumer in the MVP (manual lookup was dropped), so they mainly demonstrate consent gating and data minimisation.

Cost is moderate (one screen, two routes, a repository, a validator). If time runs short, this is the feature to slim, not the pass (9). See open question 1.

## Profile data

| Field | Editable | Needs purpose | Notes |
|---|---|---|---|
| Full name, tier, phone | No | — (`accessControl`) | Club-managed; shown read-only |
| SA ID number | Once, then masked | Open question 2 | Validated on device; after save the API returns only a masked value |
| Vehicle plates | Add / remove | `vehiclePlates` | Normalised, duplicates rejected, max 3 |
| Photo | Set / replace / remove | `photo` | Picked with `PhotosPicker`, downscaled before upload |

A field whose purpose isn't granted shows a short explanation ("You haven't allowed the club to keep your plates") instead of an editor. Granting it later is done by re-consent (feature 13 adds a proper settings entry).

## Domain (PoloDomain)

- `Member` gains `version: Int` and `idNumberMasked: String?` (never the full number).
- `SAIDNumber` — value type with a failable/throwing init: 13 digits, a real date of birth (`YYMMDD`), Luhn checksum. Typed error per failure (`length`, `birthDate`, `checksum`) for inline messages.
- `PlateNumber` — normalisation (uppercase, trimmed, internal whitespace/dashes collapsed for comparison, original spacing kept for display); 2–10 alphanumerics.

## API + mock server

- `GET /members/me` → profile incl. `version`, `idNumberMasked`, `photoUrl` (exists; DTO extended).
- `PUT /members/me/profile` `{baseVersion, plates?, idNumber?}` → updated profile with `version + 1`.
  - `baseVersion` ≠ current → **409** `profile_version_conflict` (last-writer-wins on a version, not a timestamp).
  - A field whose purpose isn't in the member's current consent → **403** `consent_missing` (server enforces; the UI only mirrors it).
  - Invalid ID / plate → **422** (server re-validates; the client check is UX).
  - ID number can be set once; changing it later → 409/422 (club desk only).
- `PUT /members/me/photo` (JPEG body) / `DELETE /members/me/photo`; `GET /members/me/photo` serves the bytes for `photoUrl`. Each bumps `version`.
- On `PUT /members/me/consent`, data whose purpose is no longer granted is dropped (open question 5).

## Data (PoloData)

- `ProfileRepository` (struct over `APIClient`, as `ConsentRepository`): `profile()`, `update(_:baseVersion:)`, `setPhoto(_:baseVersion:)`, `removePhoto(baseVersion:)`, `photo()`.
- DTO ↔ domain mapping for the new fields.
- Offline cache: the last loaded `Member` in the Keychain (`KeychainValueStore`, as the consent cache), deleted on sign-out. The photo cache: open question 3.

## Presentation (PoloMember)

```
Presentation/Profile/   ProfileView (+ section views), ProfileViewModel, PlateEditor, IDNumberEntry
```

- Entry point: open question 4.
- `ProfileViewModel` with closure seams (`load`, `save`, `setPhoto`, `removePhoto`, `onUnauthorized`), gating from the cached `ConsentRecord`.
- States: loading (cached profile shown immediately if any) → loaded; save in progress (second tap ignored); errors: `offline` ("Changes need a connection"), `conflict` (reload server version, keep nothing, explain), `consentMissing` (reload consent), `unavailable`; `.unauthorized` signs out.
- Photo: `PhotosPicker` → load `Data` → downscale to 512 px longest side, JPEG ~0.7 (in a nonisolated helper, off the main actor).

## Privacy

- Never log ID numbers, plates, names or photos; error messages don't echo input.
- The full ID number exists on device only while typed; it is never cached or shown again after save.
- Photo metadata (EXIF/GPS) is stripped by re-encoding.

## Tests

- PoloKit: `SAIDNumber` (valid, length, bad date incl. 29 Feb, checksum), `PlateNumber` (normalisation, equality), DTO mapping, `ProfileRepository` with wire JSON (409, 403, 422), mock server routes (version bump, conflict, consent enforcement, ID set-once, consent withdrawal drops data).
- PoloMember: `ProfileViewModel` — cached-then-fresh load, gating per purpose, save success bumps version, conflict reloads, offline error keeps edits, double-tap guard, unauthorized → sign-out.

## Open questions (settle before `start`)

1. Scope: full feature, slimmed, or folded into feature 9?
2. SA ID number: which consent purpose covers it, and is it required?
3. Photo storage: mock server, device only, or server + local cache?
4. Entry point: tab bar shell now, or an avatar button on Home?
5. Data of withdrawn purposes on re-consent: drop now or in feature 13?
6. Offline edits: online-only, or a profile outbox?
7. Mock server state is in memory: profile edits are lost on app relaunch — persist it?
