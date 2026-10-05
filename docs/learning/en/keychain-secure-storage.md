# Keychain & Secure Storage

## In one paragraph

The project uses three kinds of on-device storage, each chosen by what the data is:

- **Keychain**: secrets and personal data. Session tokens, the device signing key, the member's pass and name, guest names, the last accepted consent.
- **Files in Application Support**: club-wide, non-personal caches. Schedule and announcements.
- **`UserDefaults`**: tiny non-personal flags. "Added to Wallet" and "added to Calendar" ids, read state.

All of them sit behind small protocols, so repositories and view models can be tested with in-memory fakes.

## How PoloClub uses it

### `KeychainValueStore<Value: Codable>`

`Packages/PoloKit/Sources/PoloData/Persistence/KeychainValueStore.swift:25`:

- One generic-password item (`kSecClassGenericPassword`, `service` + `account`) holding JSON.
- `load()` uses `SecItemCopyMatching` with `kSecReturnData` and `kSecMatchLimitOne`. `errSecItemNotFound` → `nil`; undecodable bytes → `.corruptedValue`.
- `save()` does **update, then add on `errSecItemNotFound`** (line 54). This avoids `errSecDuplicateItem` and keeps the item's identity.
- `delete()`: a missing item is not an error.
- Accessibility: **`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`** (line 59). Readable after the first unlock, because a gate phone must keep working while locked, and **never** migrated to another device or into backups.
- Typed errors: `KeychainError.unexpectedStatus(OSStatus) | corruptedValue | encodingFailed`.
- Behind the `SecureValueStore<Value>` protocol (line 5). Tests use an in-memory fake.

### What goes where (member app, `PoloMember/App/AppContainer.swift:39`)

| Item | Store | Why |
|---|---|---|
| `member-session` (tokens + member id) | Keychain | Credentials |
| `consent` (last accepted `ConsentRecord`) | Keychain | Personal; lets the app open offline |
| `device-key` (raw Curve25519 private key) | Keychain via `DeviceKey` | Secret; must not leave the device |
| `pass` (credential + `Member`) | Keychain | Personal data (name, tier) |
| `guests` (sponsorships with guest names) | Keychain | Personal data of third parties |
| `events.json`, `announcements.json` | `FileValueStore` in Application Support | Club-wide, not personal |
| Wallet/Calendar "added" ids, read announcements | `UserDefaults` | Only ids, not personal |

The guard app keeps its `guard-session` (tokens + gate id) in the Keychain (`PoloGuard/App/AppContainer.swift:30`), so a guard can keep scanning offline after a restart.

### Keeping the Keychain in step with token rotation

`AuthSession(onChange:)` fires on every change of the tokens: sign-in, sign-out, a rotated pair, a rejected refresh. The container persists those changes. A `nonisolated static func persist` keeps the existing member or gate id and swaps only the tokens (`PoloMember/App/AppContainer.swift:106`). Without this, a refresh's new refresh token would be lost on relaunch, and the old one has already been consumed.

### `DeviceKey`

`Persistence/DeviceKey.swift:8`:

- `loadOrCreate()` runs under an `OSAllocatedUnfairLock`, so two concurrent first refreshes can't create two keys.
- `presenter()` never creates a key.
- `delete()` runs on sign-out, and the next sign-in binds new credentials to a new key.

### `FileValueStore`

`Persistence/FileValueStore.swift:16`:

- One JSON file per value, written `.atomic` (a crash mid-write leaves the old value intact).
- It lives in **Application Support**, not Caches, so the schedule survives an offline relaunch even when the system purges caches.

### Data export file

`PoloMember/App/DataExportFile.swift:20`: the export is personal data. It is written with `.completeFileProtection` to a dedicated temp folder and removed when the sheet closes and on sign-out.

### Sign-out wipes

`AppCoordinator.signOut()` (`PoloMember/App/AppCoordinator.swift:166`):

1. ends the session fence first (see [Swift Concurrency](swift-concurrency.md));
2. ends the `AuthSession`;
3. deletes the session and consent items, the pass, guests, device key, Wallet flags, file caches, calendar flags, read flags and the export file;
4. removes delivered notifications.

## Decisions & trade-offs

- **`AfterFirstUnlockThisDeviceOnly` rather than `WhenUnlocked`.** Background work and a locked gate phone still need the session. `ThisDeviceOnly` keeps secrets out of backups and device migration. Trade-off: slightly weaker protection while the device is locked after the first unlock.
- **Device key in the Keychain, not the Secure Enclave.** The Secure Enclave's CryptoKit API offers P-256 (and post-quantum ML-KEM/ML-DSA on newer OSes), not Curve25519, and the tokens are Ed25519. Trade-off: the key is software-protected, not hardware-bound.
- **One Keychain item per concept, holding JSON.** Simple, typed, and replaced atomically. A credential and its member are refreshed together, so they share one item.
- **Personal data never goes to `UserDefaults` or plain files.** Defaults hold only ids.
- **Best-effort cache writes** (`try?`). A failed cache write doesn't fail the screen: the pass still shows now, just not after an offline relaunch.

## Gotchas we hit

- **`-34018` (`errSecMissingEntitlement`) in SPM tests.** Unhosted package test bundles have no Keychain access group. Keychain tests live in the app's hosted test target (`PoloGuardTests/Keychain/KeychainValueStoreTests.swift:5`).
- **The bundle id changed for free provisioning** (`com.antonchuiev.poloclub.*`). The Keychain `service` string had to match the new prefix.
- **UI tests need a clean install.** `UITestLaunch.eraseAppData()` deletes every generic-password item with one `SecItemDelete` query, before any store opens (`Persistence/UITestLaunch.swift:18`). Keychain items survive app deletion on iOS, so you can't rely on reinstalling.

## Interview questions

1. **Where should a refresh token live on iOS, and why not `UserDefaults`?**
   In the Keychain. It is encrypted, protected by the device passcode and the data-protection classes, and not stored as a plain plist. `UserDefaults` is an unencrypted plist in the app container, so it gets backed up and is readable on a jailbroken or compromised device.

2. **Explain the `kSecAttrAccessible` classes.**
   `WhenUnlocked` (only while unlocked), `AfterFirstUnlock` (from the first unlock until reboot), `WhenPasscodeSetThisDeviceOnly` (requires a passcode, removed if the passcode is removed). The `ThisDeviceOnly` variants are excluded from backups and migration.

3. **Why do update-then-add instead of delete-then-add?**
   Delete-then-add briefly leaves no item, so a crash in between loses the value. It also resets attributes. Update-then-add is atomic for existing items and creates them only when they're missing.

4. **Why does a Keychain item survive deleting the app, and what does that imply?**
   Keychain items are stored outside the app container. A reinstall can find an old session. Apps often clear them on first launch (with a flag in `UserDefaults`). Our UI tests wipe them explicitly.

5. **When would you use the Secure Enclave?**
   For keys that must never exist in software: P-256 signing or key agreement, optionally with biometric access control. The private key can't be exported. It doesn't fit Curve25519 schemes.

6. **How do you test code that uses the Keychain?**
   Put it behind a protocol (`SecureValueStore`) and use an in-memory fake in unit tests. Test the real implementation in a hosted test target (it needs entitlements). Cover round trip, replace, delete-missing and corrupted data.

7. **What data protection does a file get by default, and when do you raise it?**
   By default files get `completeUntilFirstUserAuthentication`. Raise it to `.completeFileProtection` for sensitive files that are only needed while the device is unlocked, like the data export.

8. **Application Support vs Caches vs tmp?**
   - Application Support: persistent app data, backed up unless excluded.
   - Caches: purgeable by the system.
   - tmp: short-lived, can be purged anytime.
   An offline-first cache that must survive belongs in Application Support.

9. **Why share one device key between the pass and the guest passes?**
   All credentials on this phone are bound to one key, so one key proves "this device". Creating it under a lock prevents orphaned credentials when two first refreshes race.

10. **How do you make sure sign-out really removes personal data?**
    - One sign-out routine that clears every store: Keychain items, files, defaults flags, delivered notifications.
    - A fence that stops in-flight requests from writing back.
    - Tests that check the caches are empty after a race.

11. **What's wrong with storing the whole user object in the Keychain?**
    Nothing for small values. But the Keychain isn't a database: no querying, slow for large blobs, and items are size-sensitive. Keep it to secrets and small personal records.
