# Feature 1 — Domain & Security

## Goal

Lay the shared foundation both apps build on: domain entities and the **pass token** — what a member shows as a QR and what a guard verifies **offline**. No UI, no networking, no persistence in this feature.

## Package layout

Split the placeholder `PoloKit` target into modules. Keep **one** library product `PoloKit` that bundles all targets, so the Xcode project's existing link to `PoloKit` stays untouched; apps `import PoloDomain` / `import PoloSecurity` directly.

```
Packages/PoloKit/
  Sources/PoloDomain/      Member (+ Vehicle), Pass (+ PassKind), AccessDecision (+ DenyReason)
  Sources/PoloSecurity/    SignedCredential (+ CredentialClaims), PresentationToken (+ base64url),
                           PassIssuer, PassPresenter, PassVerifier, RotationWindow, QRCodeGenerator
  Tests/PoloSecurityTests/
```

`PoloSecurity` depends on `PoloDomain`. Remove the template `PoloKit.swift` / `PoloKitTests`.

## Domain (PoloDomain)

Plain `Sendable`, `Hashable`, `Codable` structs. Only what this and the next features need. Event, Announcement, ScanEvent, Consent and Sponsorship arrive with their features.

- `Member` — `id: UUID`, `fullName`, `tier` (`full`, `junior`, `social`), `photoURL: URL?`, `vehicles: [Vehicle]`
- `Vehicle` — `plate: String`
- `Pass` — `id: UUID`, `memberId: UUID`, `kind: PassKind`, `validFrom: Date`, `validUntil: Date`
- `PassKind` — `.member` | `.guest(sponsorId: UUID)`
- `AccessDecision` — `.allow(Pass)` | `.deny(DenyReason)` (the verified `Pass` is rebuilt from the credential claims; a separate `VerifiedPass` type would duplicate it)
- `DenyReason` — `malformed`, `unsupportedVersion`, `invalidIssuerSignature`, `invalidDeviceSignature`, `staleCode`, `notYetValid`, `expired`, `revoked`

## Token design (PoloSecurity)

The goal is a QR code that rotates, so a **screenshot is useless after about a minute**, and that can be **verified offline** with only the club's public key.

The design uses two signatures (device binding):

1. **Credential**, issued by the server.
   - It carries `{v, passId, memberId, kind, sponsorId?, validFrom, validUntil, devicePublicKey}`, encoded as JSON bytes.
   - The bytes are signed with the **club issuer key** (Curve25519 / Ed25519).
   - It is issued once per device and cached by the member app, so it is available offline.
2. **Presentation** happens on the member device every 30 seconds.
   - The device takes the current `window = floor(unixTime / 30)` and signs `credentialBytes || window (UInt64 big-endian)` with its **device private key**.
   - It shows the result as the QR.
3. **Verification** happens on the guard device, fully offline.
   - Check the issuer signature over the credential bytes with the bundled club public key.
   - Check the device signature with the `devicePublicKey` taken from inside the credential.
   - Check that `|window − currentWindow| ≤ 1`, which tolerates clock skew.
   - Check the validity dates, then the local revocation set.
   - The first failure wins. The check order is listed in the `DenyReason` section below.

The QR wire format is versioned, compact and URL-safe:

```
PC1.<b64url(credentialBytes)>.<b64url(issuerSig)>.<window>.<b64url(deviceSig)>
```

Signatures always cover the **exact bytes received**. JSON is never re-encoded before verification, which avoids canonicalization bugs.

### API sketch
- `RotationWindow(length: 30)` — `index(at:)` and `secondsRemaining(at:)` (the latter drives the countdown ring in the UI)
- `PassIssuer(signingKey:)` — `issue(pass:devicePublicKey:) throws -> SignedCredential` (used by MockServer later)
- `PassPresenter(deviceKey:window:)` — `qrPayload(for: SignedCredential, at: Date) throws -> String`
- `PassVerifier(issuerPublicKey:window:skewTolerance: 1)` — `verify(_ payload: String, at: Date, revokedPassIds: Set<UUID>) -> AccessDecision`
- `QRCodeGenerator` — `cgImage(for: String, scale:) -> CGImage?` via CoreImage `CIFilter.qrCodeGenerator()` with correction level `M`

Time is always injected (`at: Date`). Nothing reads the wall clock internally.

### DenyReason check order
1. `malformed`
2. `unsupportedVersion`
3. `invalidIssuerSignature`
   - after a valid issuer signature the claims are decoded: undecodable claims, a guest without a sponsor, or a bad device key → `malformed`; an unknown claims version → `unsupportedVersion` (a server bug, not an attack)
4. `invalidDeviceSignature`
5. `staleCode`
6. `notYetValid`
7. `expired`
8. `revoked`

## Out of scope (noted for later features)
- Anti-passback, meaning the same code scanned twice within its window. This is a guard-side rule over the scan log (feature 5/6).
- Key storage for the device key in the Keychain, and the demo issuer key fixture (features 2 and 9).
- Fetching the revocation list and syncing it (feature 3).

## Tests (Swift Testing, `PoloSecurityTests`)
- **RotationWindow:** index at window boundaries; `secondsRemaining`.
- **Verifier, allow:**
  - an untouched payload → allow, with the decoded pass fields;
  - a guest kind round-trips with its `sponsorId`;
  - window ±1 → allow.
- **Verifier, deny:**
  - window −2 → `staleCode`;
  - before `validFrom` → `notYetValid`;
  - after `validUntil` → `expired`;
  - a revoked id → `revoked`;
  - a tampered credential byte → `invalidIssuerSignature`;
  - a different issuer key → `invalidIssuerSignature`;
  - signed by a different device key → `invalidDeviceSignature`;
  - garbage, the wrong number of parts or bad base64 → `malformed`;
  - a `PC2.` prefix → `unsupportedVersion`.
- **QR:** a round-trip of a real payload through `QRCodeGenerator` and a `CIDetector` (QR) decode gives back the same string.

## Done when
- Both apps still build and import `PoloDomain` and `PoloSecurity`.
- The PoloKit tests are green on the iOS 26.2 simulator.
