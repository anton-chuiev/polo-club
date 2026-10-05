# CryptoKit Pass Tokens (Ed25519, rotating QR, offline verification)

## In one paragraph

A guard must decide ALLOW/DENY with no network. The guard device holds the club's **public** key and a cached revocation list, and nothing else: no member secrets. The design has three requirements:

- A screenshot must stop working quickly.
- A credential copied to another phone must not work there.

Two Ed25519 signatures meet them. CryptoKit calls Ed25519 `Curve25519.Signing`.

1. The **club** signs a *credential* once per device. The credential holds the pass id, member id, kind, validity dates and the device's public key.
2. Every 30 seconds the **member device** signs `credential bytes || window index` with its own private key.

To verify offline, the guard checks both signatures, the time window (± 1 window), the dates and the revocation list.

## How PoloClub uses it

### The pieces (`Packages/PoloKit/Sources/PoloSecurity/`)

| Type | Role | Where |
|---|---|---|
| `PassIssuer` | Server side: encodes `CredentialClaims` and signs them with the issuer private key | `PassIssuer.swift:13` |
| `SignedCredential` | `payload` (exact signed bytes) + `signature`; `Codable` for caching | `SignedCredential.swift:8` |
| `CredentialClaims` | Wire claims with short keys (`v`, `pid`, `mid`, `k`, `sid`, `vf`, `vu`, `dk`) to keep the QR small; sorted keys, dates in seconds | `SignedCredential.swift:19` |
| `RotationWindow` | `index = floor(unixTime / 30)`; `secondsRemaining` drives the countdown ring | `RotationWindow.swift:13` |
| `PassPresenter` | Member side: signs `deviceMessage(payload, window)` with the device key → QR string | `PassPresenter.swift:15` |
| `PresentationToken` | The QR wire format and its parser | `PresentationToken.swift:5` |
| `PassVerifier` | Guard side: decides offline; implements Domain's `PassVerifying` | `PassVerifier.swift:26` |
| `SignedCredential.pass(verifiedWith:)` | Member side: reads the pass for the card, but only after checking the issuer signature | `CredentialReader.swift:17` |
| `ClubKeys.demoIssuerPublicKey` | Bundled public key (DEMO FIXTURE) | `ClubKeys.swift:8` |

### Wire format

```
PC1.<b64url(credential payload)>.<b64url(issuer signature)>.<window>.<b64url(device signature)>
```

- `PC1` is a version prefix. Something starting with `PC` but not `PC1` gives `unsupportedVersion`; anything else gives `malformed` (`PresentationToken.swift:46`).
- Base64url without padding is safe in a QR code and in a URL (`PresentationToken.swift:65`).
- The device message is `payload` followed by `window` as a big-endian `UInt64` (`PresentationToken.swift:18`).

### Verification order (first failure wins)

`PassVerifier.verify` (`PassVerifier.swift:26`):

1. Parse → `malformed` / `unsupportedVersion`
2. Issuer signature over the **exact received bytes** → `invalidIssuerSignature`
3. Decode the claims, check the claims version → `malformed` / `unsupportedVersion` (past this point a failure means a server bug, not an attack)
4. Device signature, using the `devicePublicKey` taken *from inside* the signed claims → `invalidDeviceSignature`
5. `|window − current| ≤ skewTolerance` (1) → `staleCode`
6. `validFrom` / `validUntil` → `notYetValid` / `expired`
7. Revocation set → `revoked`

After step 2 the denial carries the pass (`.deny(reason, pass:)`), so genuine-but-refused scans are logged with the pass id. Forged codes are logged without one.

Then `GateDecision` (Domain) adds **anti-passback**: the same pass allowed in the last 10 minutes at this gate → `alreadyEntered` (`PoloDomain/GateDecision.swift:38`).

### Device key and binding

- The member app creates a `Curve25519.Signing.PrivateKey` on the first refresh and stores its raw bytes in the Keychain (`ThisDeviceOnly`) (`PoloData/Persistence/DeviceKey.swift:21`).
- It sends the public key to `POST /passes/credential`, and the server binds the credential to it.
- `presenter()` never creates a key, because a new key wouldn't match the cached credential (`DeviceKey.swift:35`).
- The member's pass and all sponsored guest passes share one device key.

### QR rendering

`QRCodeGenerator` uses `CIFilter.qrCodeGenerator()`, correction level `M`, and is scaled with `.interpolation(.none)` in SwiftUI (`QRCodeGenerator.swift:13`). See [QR Generation & Scanning](qr-scanning.md).

## Decisions & trade-offs

- **Two signatures instead of TOTP.**
  - TOTP needs a shared secret per member on the guard device. That is a roster of secrets, and a lost guard phone leaks all of them.
  - With signatures the guard holds only the public key.
  - Device binding defeats copying: the credential is useless without the private key, which never leaves the phone.
- **Signatures cover the exact bytes received; JSON is never re-encoded.** Re-encoding could change key order or number formatting and break verification (canonicalisation bugs). The payload is stored and verified as-is (`SignedCredential.swift:4`).
- **Ed25519 rather than P-256.** Small keys and signatures (32 B / 64 B) keep the QR dense but scannable. Signing is deterministic, so a bad RNG can't leak the key. The cost: no Secure Enclave support (the Enclave only offers P-256 for signatures, plus ML-KEM/ML-DSA on newer systems), so the device key is a Keychain item.
- **30 s window, ±1 window skew.** A screenshot dies within about 60–90 seconds. Phone clocks that drift by up to one window are still accepted.
- **Fail closed.** If the revocation list or the scan log can't be read, `GateDecision` throws `.localDataUnavailable` and the gate shows "cannot verify" instead of guessing.
- **Unknown claims version → `unsupportedVersion`, not `malformed`.** An old guard app shows "update the app", not "fake pass".
- **Time is always injected** (`at: Date`), so tests cover window boundaries deterministically.

### Known limitations (worth naming in an interview)

- Revocation is only as fresh as the guard's last sync. Offline, a pass revoked minutes ago still passes until the next sync.
- Anti-passback is per device: other gates' scans aren't pulled.
- The demo issuer private key is hard-coded (`DemoIssuerKey`, clearly marked). A real one lives in an HSM/KMS.
- A screenshot replayed within its 30–60 s validity, on the spot, isn't prevented by crypto alone. Anti-passback and the guard's visual check cover that.

## Gotchas we hit

- The first verifier logged denied scans without a pass id. After a valid issuer signature the pass *is* known to be genuine, so `AccessDecision.deny` gained an optional `pass` (feature 6).
- A guest credential must also be checked for `.guest` kind on the member side before its QR is shown (`SponsorshipRepository`). Otherwise a member credential could be presented as a guest.
- `try!` is used only for compile-time constant keys, guarded by a test (`DemoIssuerKeyTests`) (`ClubKeys.swift:10`).

## Interview questions

1. **Why can't the guard simply check a static QR with a pass id?**
   Anyone could print a QR with any id. Even with a signature, a static signed code can be screenshotted and shared forever. You need authenticity (a signature) plus freshness (a time window) plus binding (a device key).

2. **Explain the two-signature scheme in one breath.**
   The club signs the credential, which includes the device's public key. The device signs the credential plus the current 30-second window index. The guard checks the club signature with the bundled public key, checks the device signature with the key inside the credential, and checks that the window is current.

3. **Why not TOTP like an authenticator app?**
   TOTP is symmetric: the verifier needs every member's secret. A guard device would carry a roster of secrets, and a stolen device would compromise everyone. Asymmetric signatures need only one public key on the guard.

4. **What does clock skew tolerance protect against, and what does it cost?**
   It lets a member's phone and a guard's phone disagree by up to one window. It also lengthens how long a screenshot keeps working (up to about 90 s worst case). It's a trade-off between usability and replay resistance.

5. **Why verify the exact received bytes instead of decoding and re-encoding?**
   JSON has no canonical form, so key order, whitespace and float formatting can differ between encoders. Re-encoding can produce different bytes, and a genuine signature then fails, or worse, two different payloads look the same.

6. **Ed25519 vs ECDSA P-256?**
   Ed25519 is deterministic (no per-signature nonce to get wrong), fast, and has small fixed-size keys and signatures. P-256 is supported by the Secure Enclave and is common in PKI and Wallet. We traded hardware key storage for simplicity and compactness.

7. **Why isn't the device key in the Secure Enclave?**
   CryptoKit's `SecureEnclave` supports P-256 (and post-quantum ML-KEM/ML-DSA on newer OSes), not Curve25519. The key is a Keychain item with `AfterFirstUnlockThisDeviceOnly`, so it isn't in backups and isn't migrated to another device.

8. **How do you revoke a pass if verification is offline?**
   The guard caches a revocation list and syncs it by cursor when it has connectivity. Revocation is eventually consistent, so the window of exposure equals the time since the last sync. Short pass validity and frequent syncs reduce it.

9. **What's the purpose of the version prefix `PC1`?**
   Format evolution. A newer token format can coexist, and an old verifier can tell "I don't understand this version" (prompt an update) apart from "this is garbage" (deny as malformed).

10. **Why does the order of checks matter?**
    Cheap and structural checks come first. Crypto comes before trusting any field. The reason given to the guard should be the most fundamental one. You must never read the validity dates or the pass id of a payload whose issuer signature failed.

11. **How would you prevent a QR from being relayed live, phone to phone?**
    Crypto alone can't stop a real-time relay. Options: a challenge from the guard (NFC/BLE, which needs a channel back to the member), short windows, anti-passback, a photo or identity check by the guard. We use anti-passback and the guard's visual check.

12. **How do you test cryptographic code?**
    With fixed keys and injected dates. Cover:
    - round trips (issue → present → verify);
    - every deny reason, with crafted inputs;
    - flipping one byte breaks the issuer signature;
    - moving a code to another window breaks the device signature;
    - boundary windows (±30 s accepted, ±60 s stale).

13. **What would change for production?**
    - The issuer key goes into an HSM/KMS, with key rotation and a key id in the claims.
    - Signed revocation lists, so a tampered cache is detectable.
    - Certificate pinning for the API.
    - Possibly P-256 in the Secure Enclave for hardware-bound keys.
    - Shorter credential lifetimes.
