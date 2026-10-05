# POPIA & Privacy by Design

## In one paragraph

POPIA (South Africa's Protection of Personal Information Act, comparable to GDPR) requires:

- a lawful basis (here: **consent**) for each **purpose**;
- **data minimisation**;
- the ability to **withdraw** consent;
- **access** to one's data;
- **deletion**;
- security safeguards.

PoloClub turns these into product rules:

- versioned consent per purpose, nothing pre-ticked;
- personal data collected only for a purpose that has been granted;
- withdrawal that differs from deletion;
- a server-built data export;
- account deletion;
- personal data kept only in the Keychain, never in logs.

## How PoloClub uses it

### Consent model (Domain)

`Packages/PoloKit/Sources/PoloDomain/Consent.swift`:

- `ConsentPurpose`: `accessControl` (required: pass issuing and gate scan log) and `clubUpdates` (optional) (line 4).
- `ConsentPolicy(version, items)`:
  - `isSatisfied(by:)` is true only if the record's **version matches** and every **required** purpose is granted (line 40);
  - a new policy version means everyone agrees again.
- `ConsentRecord(version, grantedPurposes, recordedAt)`:
  - a **tolerant reader** drops purposes this build doesn't know, so a cached v1 record (with the old `vehiclePlates`/`photo`) still decodes and opens the app offline (line 67);
  - a *policy* with an unknown purpose is still rejected, because the member can't agree to text the app can't show.

### Consent flow (member app)

- After sign-in the route is always `.consent`, and the screen skips itself if the server already has a current record. Nothing is pre-ticked, not even the required purpose.
- The last accepted record is cached in the Keychain. At launch, a cached record goes straight to Home, offline included. Once online, only the **policy version** is re-checked (`revalidateConsent`, `PoloMember/App/AppCoordinator.swift:243`).
- A 409 on "Agree" (the policy changed meanwhile) reloads the policy and clears the choices.

### Privacy screen (More → Privacy)

Everything here is online only, because there's no outbox for rights requests.

- **Change optional purposes**: saved immediately as a new record.
- **Withdraw club access** (a `PUT` without `accessControl`):
  - the server records it (consent history is append-only), revokes the member's pass and the guest passes that haven't finished (`MockServer+Privacy.swift:93`);
  - the app ends the session fence, clears the pass, guests, Wallet flags and the cached consent, and routes to the consent screen (`AppCoordinator.accessDidWithdraw`, `PoloMember/App/AppCoordinator.swift:224`);
  - agreeing again issues a **fresh pass id**. A pass revoked for another reason, e.g. a lost card, isn't replaced.
- **Export**:
  - `GET /members/me/export` is **built on the server**, which is the source of truth and holds consent history, gate scans and cancelled guests that the device doesn't;
  - the app passes the bytes through unparsed (`AccountRepository.exportData`), writes them with `.completeFileProtection` and shares them via `ShareLink`;
  - the file is removed when the sheet closes and on sign-out (`PoloMember/App/DataExportFile.swift`).
- **Delete account**:
  - `DELETE /members/me` erases the member, phone mapping, consents and guest names;
  - it revokes their passes first, so offline gates deny them after a sync;
  - it **keeps gate scans**, which hold only pass id, gate and time: a pseudonymised security record (`MockServer+Privacy.swift:74`);
  - then the app runs the full sign-out wipe.

### Minimisation decisions

- **Plates, SA ID number and photo were dropped from the MVP.** Nothing used them; manual plate/ID lookup was deferred. Collecting unused personal data contradicts minimisation. Policy v2 removed those purposes.
- **Guard device**: no member roster. A scan log holds pass ids, never names. The result screen shows "Member pass · A1B2C3D4" (the first block of the pass id).
- **Guest sponsorship**: name and date only. The guest's name is shown only in the sponsor's app, never in the credential, the logs or at the gate (`PoloDomain/Sponsorship.swift:16`).
- **Push payloads** carry no personal data.
- **Notifications** are their own purpose. Permission is asked only with `clubUpdates`. Withdrawing it removes delivered notifications and suppresses foreground banners (`NotificationPermission.swift:32`, `AppDelegate.swift:27`).

### Security safeguards

- Personal data and secrets go only to the Keychain (`ThisDeviceOnly`). `UserDefaults` holds ids only.
- **Sign-out wipes everything**, and `SessionFence` prevents an in-flight refresh from writing the previous member's data back.
- **Never log personal data** (ID numbers, plates, names, photos, tokens). This is a coding standard.
- DEMO keys and secrets are clearly marked as fixtures.

## Decisions & trade-offs

- **Withdrawal ≠ deletion.** Consent is the legal basis for processing, not the membership. A member may withdraw access, for example temporarily, without losing their account history.
- **Append-only consent history.** It serves as audit evidence: what was agreed, which version, when.
- **The export is not reconstructed on the device**, because the server holds more. The app treats it as an opaque document.
- **Gate scans survive deletion** as pseudonymised security records. Justified by legitimate interest and security. Name it as a deliberate decision.
- **Online-only rights requests.** Queuing a deletion offline would give the user false assurance.

## Gotchas we hit

- `ConsentRecord` decoding failed after policy v2 removed purposes, because an old cached v1 record had `photo`. Fixed with the tolerant reader.
- The in-memory mock server forgets consents on relaunch. The app re-checks only the policy version at launch, and Privacy falls back to the cached record (`PoloMember/App/AppCoordinator.swift:108`).
- Notification permission can't be revoked by the app, only in Settings. The app instead stops showing banners and clears delivered ones.

## Interview questions

1. **What are the key POPIA/GDPR principles you applied?**
   Lawful basis (consent per purpose), purpose limitation, minimisation, transparency (plain-language summaries), data subject rights (access/export, withdrawal, deletion), security safeguards, and accountability (an append-only consent history).

2. **Why version the consent policy?**
   Consent covers specific text. If the text changes, the old agreement doesn't cover the new terms. The version links each record to the exact text and forces re-consent.

3. **Why nothing pre-ticked, even the required purpose?**
   Consent must be an affirmative, informed act. Pre-ticked boxes aren't valid consent. For a required purpose the member still has to tick it actively, or sign out.

4. **What's the difference between withdrawing consent and deleting the account?**
   Withdrawal stops processing for that purpose (here: the pass is revoked) but keeps the account and its history. Deletion erases personal data, except what has another legal basis, like pseudonymised security logs.

5. **How do you handle an old cached record after the schema of purposes changes?**
   A tolerant reader: decode known values and drop unknown ones, so the app still opens offline. Then re-check the policy online and ask for consent again if needed.

6. **Where do you store personal data on the device and why?**
   In the Keychain with `ThisDeviceOnly`: encrypted, not backed up, not migrated. Never in `UserDefaults`, logs, or crash reports. Club-wide data (schedule) can go to plain files.

7. **How do you make sure personal data doesn't outlive sign-out?**
   One sign-out routine that clears every store, plus a session fence so late network responses can't write it back. Tested deterministically.

8. **Why build the data export on the server?**
   The server is the source of truth and holds data the device never sees: scans from guard devices, consent history, cancelled guests. A device-built export would be incomplete.

9. **How do you protect an exported file?**
   Complete file protection, a dedicated temp directory, removal after sharing (when the screen closes) and on sign-out, and the system share sheet so the user picks the destination.

10. **What does data minimisation look like on the guard device?**
    No member list or names on the device. A scan log with pass ids only. Verification works from a public key and revocations, and the screen shows a short pass id, not a name.

11. **What about logging and analytics?**
    Never log names, ID numbers, plates, tokens or photos. Analytics, if any, must be purpose-bound and consented. Crash reports must be scrubbed.

12. **How would you handle a data-subject access request at scale?**
    An authenticated endpoint that compiles a machine-readable export from all systems, asynchronously if it's large, delivered securely, with an audit trail. Our `GET /members/me/export` is the synchronous MVP version.
