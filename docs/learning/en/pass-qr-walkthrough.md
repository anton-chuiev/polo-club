# One Pass, End to End: From Signature to ALLOW (line by line)

[Русская версия](../ru/pass-qr-walkthrough.md)

This file complements [CryptoKit Pass Tokens](cryptokit-pass-tokens.md) and [QR Generation & Scanning](qr-scanning.md). Those explain *why* the design is what it is. This one shows *exactly what happens*, line by line: from the first credential request to the scan landing in the guard's log.

`path:line` references are a snapshot of `main` on 2026-10-06.

## In short

No keys or hashes have to "match". A QR is valid because it carries **two Ed25519 signatures**, and the guard checks them mathematically, without a network:

1. The **club signature** over the credential (pass id, dates, the phone's public key). Made once, on the server.
2. The **phone signature** over `credential + the 30-second window number`. Made again every 30 seconds.

Ed25519 does hash internally (SHA-512), but that's hidden inside the algorithm. We store no reference hashes and compare nothing. The question is always the same: "Did the holder of this public key sign these bytes?"

## Signatures in one minute

Each party has a key pair: a **private** key (secret, used to sign) and a **public** key (shareable, used to verify).

```
signature = sign(privateKey, message)             // sign the bytes
isValid   = verify(publicKey, message, signature) // true / false
```

- Without the private key a matching signature can't be forged.
- Change a single byte of `message` and `verify` returns `false`.
- The public key doesn't help a forger, so it's safe on the guard's phone.

## Parties and their keys

| Who | Holds | Why |
|---|---|---|
| Club server | the club (issuer) private key | issues passes |
| Member's phone | its own private **device key** (Keychain, `ThisDeviceOnly`) + the credential from the server | signs the QR every 30 s |
| Guard's phone | the club **public** key (`ClubKeys.swift:8`) + a cached revocation list | verifies passes offline |

---

## Stage 0. The server issues a pass bound to the phone

Once, online: the first time the Pass tab opens, or on pull-to-refresh. Without this stage there's nothing to sign a QR with.

### 0.1. The phone creates its key

`Packages/PoloKit/Sources/PoloData/Persistence/DeviceKey.swift`

```swift
21  func loadOrCreate() -> Curve25519.Signing.PrivateKey? {
22      creation.withLockUnchecked {
23          if let key = existing() { return key }
24          let key = Curve25519.Signing.PrivateKey()
25          do {
26              try store.save(key.rawRepresentation)
27              return key
```

- **22**: a lock. The Pass and Guests tabs can ask for the key at the same time. Without the lock two keys would be created, and one credential would end up bound to a key that was already overwritten.
- **23**: the key is already in the Keychain, so return it.
- **24**: a new Ed25519 private key: 32 random bytes. The public key is derived from them.
- **26**: saved to the Keychain as `ThisDeviceOnly`. It never goes into a backup, iCloud or another phone. Copy protection rests on this.

### 0.2. Requesting the credential

`Packages/PoloKit/Sources/PoloData/Repositories/PassRepository.swift`

```swift
64  public func refresh() async throws(PassError) -> MemberPass? {
65      let generation = fence.current()
66      guard let key = deviceKey.loadOrCreate() else { throw .deviceKeyUnavailable }
...
70          credential = try await api.send(PoloAPI.credential(devicePublicKey: key.publicKey))
```

- **65**: remember the session generation. If the user signs out while the request is in flight, the response won't reach the cache (see the sign-out race fix).
- **66**: the key from step 0.1.
- **70**: `POST /passes/credential` with the **public** key in the body. The private key never leaves the phone.

### 0.3. The server finds the pass

`Packages/PoloKit/Sources/PoloMockServer/MockServer+Routes.swift`

```swift
125 private func credential(_ request: MockRequest, memberId: UUID) -> MockResponse {
126     guard let body = decode(CredentialRequestDTO.self, from: request),
127           let deviceKey = try? Curve25519.Signing.PublicKey(rawRepresentation: body.devicePublicKey)
128     else { return .badRequest }
129     let revoked = Set(revocations.map(\.passId))
130     guard let pass = passes.first(where: { $0.memberId == memberId && $0.kind == .member && !revoked.contains($0.id) }) else {
131         return .error(status: 404, code: "pass_not_found", message: "This member has no active pass.")
132     }
133     guard let credential = try? issuer.issue(pass: pass, devicePublicKey: deviceKey) else { return .issueFailed }
134     return .encoding(CredentialDTO(credential))
```

- **125**: `memberId` comes from the access token (`withMember`), not the request body, so nobody can ask for someone else's pass.
- **127**: check that the body holds a valid 32-byte public key.
- **129–131**: find the member's active, unrevoked pass. None → 404, and the app shows "no active pass".
- **133**: sign it (step 0.4).

### 0.4. The club signature

`Packages/PoloKit/Sources/PoloSecurity/PassIssuer.swift`

```swift
13  public func issue(pass: Pass, devicePublicKey: Curve25519.Signing.PublicKey) throws -> SignedCredential {
14      let payload = try CredentialClaims(pass: pass, devicePublicKey: devicePublicKey.rawRepresentation).encoded()
15      let signature = try signingKey.signature(for: payload)
16      return SignedCredential(payload: payload, signature: signature)
```

- **14**: the claims are encoded as JSON bytes (`SignedCredential.swift:76`), with sorted keys and dates in Unix seconds. Roughly:
  ```json
  {"dk":"<the phone's 32-byte key>","k":"member","mid":"…","pid":"…","v":1,"vf":1790000000,"vu":1821536000}
  ```
  The key field is `dk`: the club writes into the pass **which phone** it was issued to.
- **15**: `signingKey` is the club's private key. It exists only on the server (a `DemoIssuerKey` fixture in the demo). The result is a 64-byte signature over **exactly these bytes**.
- **16**: the `{payload, signature}` pair is the credential.

### 0.5. The phone verifies and caches it

`PassRepository.swift`

```swift
83      let memberPass = try memberPass(credential: credential, member: member)
86      fence.save(ifStill: generation) { try? cache.save(CacheEntry(credential: credential, member: member)) }
...
103     guard let pass = try? credential.pass(verifiedWith: issuerPublicKey) else { throw .invalidCredential }
```

- **103**: the phone checks the club signature itself (`CredentialReader.swift:18`), so a tampered Keychain cache can't put made-up dates on the card.
- **86**: the credential goes into the Keychain. From here on the QR needs no network.

---

## Stage 1. The member's phone generates the QR (every 30 s, offline)

### 1.1. The screen ticks once a second

`PoloMember/Presentation/Pass/ReadyPassView.swift`

```swift
12  TimelineView(.periodic(from: .now, by: 1)) { context in
13      let status = viewModel.status(at: context.date) ?? .expired
...
18          image: viewModel.qrImage(at: context.date),
19          secondsRemaining: viewModel.secondsRemaining(at: context.date),
```

- **12**: `TimelineView` redraws its content every second and passes the time in `context.date`. No custom timers, no `Task.sleep`.
- **13**: a pass that isn't valid yet or has expired shows no QR.
- **18**: the QR image for this moment.
- **19**: seconds until the code changes, for the countdown ring.

### 1.2. One code per window

`PoloMember/Presentation/Pass/PassViewModel.swift`

```swift
134 private func code(at date: Date) -> (payload: String?, image: CGImage?)? {
135     guard case .ready(let memberPass) = phase, status(at: date) == .active else { return nil }
136     let index = window.index(at: date)
137     if let currentCode, currentCode.window == index, currentCode.credential == memberPass.credential {
138         return (currentCode.payload, currentCode.image)
139     }
140     let payload = makeCode(memberPass.credential, date)
141     let image = payload.flatMap { qrGenerator.cgImage(for: $0) }
142     currentCode = (index, memberPass.credential, payload, image)
```

- **135**: a code is built only for an active pass.
- **136**: the current window number (step 1.3).
- **137–138**: the screen redraws every second, but there's no point signing and rendering the QR 30 times per window. While the window and credential are unchanged, return the cached image. A new signature appears exactly once every 30 s.
- **140**: `makeCode` is a closure from `PoloMember/App/AppCoordinator.swift:72`:
  ```swift
  makeCode: { credential, date in try? passes.presenter().qrPayload(for: credential, at: date) }
  ```
  `passes.presenter()` → `DeviceKey.presenter()` (`DeviceKey.swift:35`) loads the private key from the Keychain. It **never creates** one here: a new key wouldn't match the `dk` in the credential.
- **141**: the string becomes an image (step 1.7).
- **142**: remember the result for this window.

### 1.3. The window number

`Packages/PoloKit/Sources/PoloSecurity/RotationWindow.swift`

```swift
13  public func index(at date: Date) -> UInt64 {
14      UInt64(max(0, date.timeIntervalSince1970) / length)
```

- Seconds since 1970, divided by 30, fraction dropped: `1 791 000 015 / 30 → 59 700 000`. Thirty seconds later it's `59 700 001`.
- The member's phone and the guard's phone compute this **each from its own clock**, exchanging nothing. That's how rotation stays in sync without a server.

### 1.4. The phone signature

`Packages/PoloKit/Sources/PoloSecurity/PassPresenter.swift`

```swift
15  public func qrPayload(for credential: SignedCredential, at date: Date) throws -> String {
16      let index = window.index(at: date)
17      let message = PresentationToken.deviceMessage(credentialPayload: credential.payload, window: index)
18      let signature = try deviceKey.signature(for: message)
19      return PresentationToken(credential: credential, window: index, deviceSignature: signature).encoded
```

- **16**: the window number, e.g. `59 700 000`.
- **17**: build the message to sign (step 1.5).
- **18**: sign it with **the phone's private key**: 64 bytes. This is the part that changes every 30 seconds.
- **19**: pack everything into a string (step 1.6).

### 1.5. What exactly the phone signs

`Packages/PoloKit/Sources/PoloSecurity/PresentationToken.swift`

```swift
18  static func deviceMessage(credentialPayload: Data, window: UInt64) -> Data {
19      var message = credentialPayload
20      withUnsafeBytes(of: window.bigEndian) { message.append(contentsOf: $0) }
21      return message
```

- **19**: first the credential bytes, the club's JSON.
- **20**: then the window number as 8 big-endian bytes: `59 700 000` → `00 00 00 00 03 8E F3 20`. The byte order is explicit so the guard is guaranteed to rebuild the same bytes.
- The signature says "I, the holder of key `dk`, present **this** pass in **this** window". It can't be moved to another pass or another window.

### 1.6. The QR string

`PresentationToken.swift`

```swift
28  var encoded: String {
29      [
30          Self.versionPrefix,                                   // "PC1"
31          credential.payload.base64URLEncodedString(),          // the pass JSON
32          credential.signature.base64URLEncodedString(),        // club signature
33          String(window),                                       // "59700000"
34          deviceSignature.base64URLEncodedString(),             // phone signature
35      ].joined(separator: ".")
```

- **30**: the format version. If `PC2` ever ships, an old guard app answers an honest `unsupportedVersion` instead of "garbage".
- **31, 32, 34**: binary data as base64url (no `+ / =`), safe in a QR and in a URL.
- **33**: the window number in plain text. The guard needs it to rebuild the same message. It can't be forged: it's covered by the phone signature.
- Result: `PC1.eyJkayI6….Xk3f….59700000.Qm9p…`, about 450 characters.

### 1.7. The image

`Packages/PoloKit/Sources/PoloSecurity/QRCodeGenerator.swift`

```swift
14  let filter = CIFilter.qrCodeGenerator()
15  filter.message = Data(string.utf8)
17  filter.correctionLevel = "M"
18  guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) else {
21  return context.createCGImage(output, from: output.extent)
```

- **14–15**: the built-in CoreImage filter, fed the string's bytes.
- **17**: correction level "M": the code still reads with ~15% hidden by glare or a scratch.
- **18**: the filter outputs "1 module = 1 pixel"; scale it up 10×.
- **21**: render to a `CGImage`. `PassCodeView.swift:15` sets `.interpolation(.none)` so module edges stay sharp. The white backing (`PassCodeView.swift:29`) is there because scanners need a light quiet zone, in dark mode too.

---

## Stage 2. The guard's phone reads it

### 2.1. Picking a scanner

`PoloGuard/Presentation/Gate/Scanner/QRScannerView.swift`

```swift
28  if AVCaptureDevice.default(for: .video) == nil {
...
31      switch access {
32      case .authorized:
33          if DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
34              DataScannerView(isActive: isActive, onScan: onScan)
35          } else {
36              CaptureScannerView(isActive: isActive, onScan: onScan)
```

- **28**: no camera (simulator): use the DEBUG "Simulate scan" button.
- **31–32**: camera access granted.
- **33–34**: VisionKit, if the device supports it.
- **35–36**: otherwise the AVFoundation fallback (`CaptureScannerView.swift`).

### 2.2. VisionKit hands over a string

`PoloGuard/Presentation/Gate/Scanner/DataScannerView.swift`

```swift
11  let scanner = DataScannerViewController(
12      recognizedDataTypes: [.barcode(symbologies: [.qr])],
...
14      recognizesMultipleItems: false,
...
24  if isActive, !scanner.isScanning {
26      try? scanner.startScanning()
27  } else if !isActive, scanner.isScanning {
28      scanner.stopScanning()
...
52  for item in addedItems {
53      if case .barcode(let barcode) = item, let payload = barcode.payloadStringValue {
54          onScan(payload)
```

- **12**: recognise QR codes only.
- **14**: one code at a time.
- **24–28**: while an ALLOW/DENY result is on screen (`isActive == false`) the camera is stopped, so the same QR isn't read twice.
- **52–54**: VisionKit finds the QR in the frame and decodes it. We receive **a plain string** `PC1.…`. No cryptography happens at this step.

### 2.3. Into the view model

`PoloGuard/Presentation/Gate/GateView.swift:57`

```swift
QRScannerView(isActive: viewModel.isScanning && !isShowingScanLog) { payload in
    Task { await viewModel.handleScan(payload) }
}
```

---

## Stage 3. Verify and log

### 3.1. The gate pipeline

`PoloGuard/Presentation/Gate/GateViewModel.swift`

```swift
51  func handleScan(_ payload: String) async {
52      guard state == .scanning else { return }
53      state = .verifying
55      let scannedAt = now()
...
58          verdict = try await gate.decide(payload: payload, at: scannedAt)
59      } catch {
60          state = .cannotVerify
61          return
```

- **52**: the scanner can report a code twice in a row; the second call is dropped.
- **53**: show "Checking pass…".
- **55**: the scan time is captured once and used for both the check and the log.
- **58**: the decision uses local data only (step 3.2).
- **59–61**: if the revocation list or the scan log can't be read, the gate **fails closed**: can't check, so nobody gets in.

### 3.2. The gate rules

`Packages/PoloKit/Sources/PoloDomain/GateDecision.swift`

```swift
25  public func decide(payload: String, at date: Date) async throws(GateDecisionError) -> GateVerdict {
26      let revokedPassIds = try await loadRevokedPassIds()
27      return try await applyAntiPassback(to: verifier.verify(payload, at: date, revokedPassIds: revokedPassIds), at: date)
```

- **26**: revoked passes from SwiftData, pulled during the last sync.
- **27**: crypto check first (3.3), then anti-passback (3.4). `verifier` is a `PassVerifier` holding the club public key (`PoloGuard/App/AppContainer.swift:51`).

### 3.3. The crypto check

`Packages/PoloKit/Sources/PoloSecurity/PassVerifier.swift:26`. Checks run in order; the first failure is a DENY.

**A. Parse the string** (`PresentationToken.swift:44`)

```swift
45  let parts = string.split(separator: ".", omittingEmptySubsequences: false)
46  guard let prefix = parts.first, prefix.hasPrefix("PC") else { throw .malformed }
47  guard prefix == Self.versionPrefix else { throw .unsupportedVersion }
48  guard parts.count == 5,
```

- **45**: split on dots, the mirror of step 1.6.
- **46**: not our QR at all → `malformed`.
- **47**: ours, but a newer version → `unsupportedVersion`.
- **48**: exactly 5 parts, base64 decodes, the window is a number.

**B. The club signature**

```swift
34  guard issuerPublicKey.isValidSignature(token.credential.signature, for: token.credential.payload) else {
35      return .deny(.invalidIssuerSignature, pass: nil)
```

- The question: "Were these payload bytes signed with the club's private key?" A QR not made by the club, or a single changed byte (date, id, `dk`) → DENY.
- It checks **the exact bytes from the QR**, with no JSON re-encoding, so key order or number formatting can't break the signature.
- `pass: nil`: the pass can't be trusted, so the scan is logged without an id.

**C. Read the contents**

```swift
38  guard let claims = try? CredentialClaims.decode(token.credential.payload) else {
41  guard claims.version == CredentialClaims.currentVersion else {
44  guard let pass = claims.pass,
45        let deviceKey = try? Curve25519.Signing.PublicKey(rawRepresentation: claims.devicePublicKey)
```

- **38**: the JSON is parsed only now. Its contents can be trusted only after the signature check.
- **44**: the pass: id, member, dates.
- **45**: `dk`, the phone's public key, comes **from the club-signed payload**. The guard has never seen this phone, but the club vouched for its key.

**D. The phone signature**

```swift
49  guard deviceKey.isValidSignature(token.deviceSignature, for: token.deviceMessage) else {
50      return .deny(.invalidDeviceSignature, pass: pass)
```

- The guard **rebuilds** `token.deviceMessage` with the same function as step 1.5: `payload + window (8 bytes)`.
- The question: "Did the phone the club issued this pass to sign these bytes?" A credential copied to another phone fails here: that phone has no private key for `dk`.
- Change the window number in the string and the message changes, so the signature fails.
- Now it's `pass: pass`: the pass itself is genuine, only this presentation is wrong. The log shows whose pass it was.

**E. Freshness**

```swift
53  let current = window.index(at: date)
54  let drift = current > token.window ? current - token.window : token.window - current
55  guard drift <= skewTolerance else { return .deny(.staleCode, pass: pass) }
```

- **53**: the current window by **the guard's clock**.
- **54**: the absolute difference. The subtraction goes through a comparison because `UInt64` can't go negative: it would crash.
- **55**: ±1 window of tolerance for clock drift and the moment the code changes. A screenshot lives about 30–60 seconds.

**F. Dates and revocation**

```swift
57  guard date >= pass.validFrom else { return .deny(.notYetValid, pass: pass) }
58  guard date < pass.validUntil else { return .deny(.expired, pass: pass) }
59  guard revokedPassIds.contains(pass.id) == false else { return .deny(.revoked, pass: pass) }
61  return .allow(pass)
```

- **57–58**: the dates come from the club-signed payload, so they can be trusted.
- **59**: revocation is the one thing that can't be baked into the QR in advance. That's why the guard keeps a local copy of the list.
- **61**: every check passed.

### 3.4. Anti-passback

`GateDecision.swift`

```swift
39  guard case .allow(let pass) = decision else { return GateVerdict(decision: decision) }
...
42      earlierEntry = try await scanLog.lastAllowedScan(passId: pass.id, after: date.addingTimeInterval(-reentryWindow))
...
46  guard let earlierEntry else { return GateVerdict(decision: decision) }
47  return GateVerdict(decision: .deny(.alreadyEntered, pass: pass), earlierEntry: earlierEntry)
```

- **39**: only passes that already got ALLOW are checked.
- **42**: was this pass let in during the last 10 minutes? This catches "walk in, hand the phone to a friend over the fence".
- **47**: DENY with the earlier entry's time, shown to the guard.

### 3.5. Log and sync

`GateViewModel.swift`

```swift
64  let event = ScanEvent(
65      id: makeEventId(),
66      passId: verdict.decision.pass?.id,
67      gateId: gateId,
68      scannedAt: scannedAt,
69      decision: ScanDecision(verdict.decision)
70  )
71  let isLogged = (try? await scanLog.record(event)) != nil
72  state = .decided(verdict, isLogged: isLogged)
...
74  guard isLogged else { return }
75  await sync()
```

- **65**: a new UUID, which is also the idempotency key. Re-uploading never duplicates the scan on the server.
- **66**: the pass id, or `nil` when the club signature failed.
- **71**: written to SwiftData **before** any network.
- **72**: full-screen ALLOW/DENY with haptics, immediately, not waiting on the network.
- **75**: try to upload the outbox. No network → the scan stays pending until the next `SyncEngine` run.

---

## The whole thing in one diagram

```
MEMBER                                      GUARD
credential = {payload, sig_club}            club public key (bundled)
phone private key                           revocation list (cached)

window = floor(now / 30)                    parse PC1.*.*.*.*
msg = payload + window                      ✓ sig_club over payload        ← club key
sig_phone = sign(phone_key, msg)            dk = payload.dk
QR = PC1.payload.sig_club.window.sig_phone  ✓ sig_phone over payload+window ← dk
          ──── camera ────▶                 ✓ |window − now/30| ≤ 1
                                            ✓ vf ≤ now < vu
                                            ✓ pid ∉ revocations
                                            ✓ no entry in last 10 min
                                            → ALLOW → log → sync
```

## Why it can't be forged

| Attack | What stops it |
|---|---|
| Draw a QR for a made-up pass | no club private key — step B |
| Take a real credential and change the dates | club signature fails — step B |
| Put your own `dk` into the payload | payload changed — step B |
| Copy the credential to another phone | no private device key — step D |
| Change the window number in the string | phone signature fails — step D |
| Forward a screenshot of the QR | window stale after 30–60 s — step E |
| Pass has been revoked | revocation list — step F |
| Walk in, then hand the phone over | anti-passback — step 3.4 |

The chain of trust:

```
club public key (bundled with the guard app)
   └─ verifies the club signature over the payload
        └─ the payload carries dk (the phone's public key)
             └─ dk verifies the phone signature over payload + window
```

The guard trusts only the club key. It trusts the phone key because the club vouched for it. The window number inside the signature makes the QR single-use in time.

## Questions & limitations

### Why does the member app have the club public key (step 0.5)?

Step 0.5 runs in **PoloMember**. The key is a default parameter: `issuerPublicKey = ClubKeys.demoIssuerPublicKey` (`PassRepository.swift:47`). Guest passes do the same: `SponsorshipRepository.swift:155`. `ClubKeys` lives in the shared PoloSecurity module, so the key is bundled with both apps.

The card shows data taken **from the credential itself**: dates, kind, a guest's visit day. Checking the club signature before showing it gives:

- **Protection from a corrupted cache**: a tampered or damaged Keychain item can't show made-up dates.
- **An honest UI**: the guard would reject a credential with a bad signature anyway, and it's better to find out on the phone than at the gate.
- **Guest pass checks**: the club signature plus `kind == .guest`. The visit day exists only inside the signed credential.

This is **not a security boundary**: a patched member app gains nothing, because the guard checks everything at the gate. The key is public and can't forge anything.

### How is `versionPrefix` set and updated (step 3.3 A)?

It's a constant, `static let versionPrefix = "PC1"` (`PresentationToken.swift:6`). The server never sends it; it changes only with an app release. There are two versions:

| What | Where | What it versions |
|---|---|---|
| `PC1` | `PresentationToken.swift:6` | the QR string format and what the phone signs |
| `"v": 1` | `CredentialClaims.currentVersion`, `SignedCredential.swift:20` | the JSON fields of the server's credential |

Exactly one version is accepted today. Rolling out a new one:

1. Update the **guard apps** to accept both `PC1` and `PC2`.
2. Switch the **member apps** to `PC2`.
3. Drop `PC1` once old clients are gone.

The reverse order breaks entry: an old guard app answers `unsupportedVersion`.

The prefix isn't covered by any signature. With a single version, tampering only yields an unreadable string, which is a DENY. Once a second version exists this opens a **downgrade attack**: checking a code by a weaker format's rules. So `PC2` should put the version into the message the phone signs.

### Is it safe to check the window against the guard's clock (step 3.3 E)?

Offline there's no other time source; TOTP codes work the same way. The limits are these.

**The guard's clock.** A club phone; iOS keeps the time in sync.

- A clock off by more than 30–60 s makes genuine codes fail with `staleCode`. That fails closed: annoying, but safe.
- A clock set **back** lets old screenshots through (and `validFrom`/`validUntil` use the same time). This needs physical access to the guard's phone.
- The code has **no defence** against this today. A cheap improvement: remember the server time at the last successful sync and treat the gate's time as suspect if it's earlier.

**The member's clock.** The phone signs **any** window. The holder can move the clock forward, generate a QR for "tomorrow 10:00" and hand a screenshot to a friend, who gets ALLOW at that exact minute.

- Only the **legitimate holder** with their device key can do this. Stealing and reusing someone else's code still doesn't work.
- Anti-passback blocks a second entry on this pass for 10 minutes, but only at the same gate: each gate keeps its own log.
- In effect it's the same as lending the phone to a friend.

Closing this is out of MVP scope:

- the **member's photo** on the guard's screen (photo collection was dropped from the MVP);
- a **challenge from the gate**: the phone signs a one-time number the guard shows. This needs a two-way exchange (NFC/BLE or a second QR).

**Bottom line:** freshness by the guard's clock protects against **theft and forwarding** of a code by outsiders, not against **collusion by the holder**. A deliberate trade-off for the MVP.
