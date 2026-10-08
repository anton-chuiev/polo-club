# PassKit & Apple Wallet

## In one paragraph

The brief asks for "Add to Apple Wallet" for the member's digital pass. A real Wallet pass is a signed `.pkpass` bundle (a JSON description, images, a manifest and a signature). Signing it needs a **Pass Type ID certificate from a paid Apple Developer account**, which this project doesn't have. So Wallet sits behind a `WalletService` protocol. The demo uses `MockWalletService`, which pretends the add succeeded and remembers which pass ids were "added". The real flow is documented in code.

## How PoloClub uses it

- **`WalletService`** protocol (`PoloMember/App/WalletService.swift:9`): `isAvailable`, `contains(passId:)`, `add(_ pass: MemberPass) async`, `removeAll()`.
- **`MockWalletService`** (`WalletService.swift:20`):
  - `isAvailable` is the real `PKPassLibrary.isPassLibraryAvailable()`, so the button is hidden where Wallet doesn't exist (e.g. some iPads);
  - `add` stores the pass id in `UserDefaults` (ids only, no personal data);
  - `removeAll` runs on sign-out and withdrawal.
- **`PassViewModel`** (`PoloMember/Presentation/Pass/PassViewModel.swift:66`):
  - `canAddToWallet` = ready phase + Wallet available + not already added;
  - `addToWallet()` guards against double taps with `isAddingToWallet`;
  - after the add, the button becomes an "Added to Wallet" label.
- **UI**: `AddPassToWalletButton` is a `UIViewRepresentable` around the system `PKAddPassButton` (`PoloMember/Presentation/Pass/AddPassToWalletButton.swift:6`). SwiftUI's own `AddPassToWalletButton` needs real `PKPass` data up front, which the demo can't sign.
- Tests use `FakeWalletService` (`PoloMemberTests/Mocks/FakeWalletService.swift`).

## How it would work in production

The mock exists only because a `.pkpass` is signed with a **Pass Type ID certificate**, which only the paid Apple Developer Program issues. The `WalletService` protocol is the seam: the real implementation drops in and `PassViewModel` doesn't change.

### Inside a `.pkpass`

A zip archive with a `.pkpass` extension:

```
member.pkpass
├── pass.json        ← the pass content and behaviour
├── icon.png         ← required (+ @2x, @3x); logo.png, strip.png … by pass style
├── manifest.json    ← { "pass.json": "<SHA-1>", "icon.png": "<SHA-1>", … }
└── signature        ← PKCS #7 signature of manifest.json with the Pass Type ID certificate
```

The integrity chain mirrors our `PassVerifier`: the manifest hashes every file and the signature covers the manifest. Wallet checks the signature (an Apple certificate for this Team ID and Pass Type ID), then the hashes. Change a single byte and the pass won't add.

A sample `pass.json` for the club:

```json
{
  "formatVersion": 1,
  "passTypeIdentifier": "pass.com.antonchuiev.poloclub.member",
  "teamIdentifier": "ABCDE12345",
  "serialNumber": "<pass.id>",
  "organizationName": "Polo Club",
  "description": "Polo Club membership pass",
  "generic": {
    "primaryFields":   [{ "key": "member", "label": "MEMBER",      "value": "No. 0042" }],
    "auxiliaryFields": [{ "key": "valid",  "label": "VALID UNTIL", "value": "2027-09-30T00:00:00+02:00", "dateStyle": "PKDateStyleMedium" }]
  },
  "barcodes": [{ "format": "PKBarcodeFormatQR", "message": "PCW1.…", "messageEncoding": "iso-8859-1" }],
  "expirationDate": "2027-09-30T00:00:00+02:00",
  "locations": [{ "latitude": -26.0, "longitude": 28.0, "relevantText": "Welcome to the club" }],
  "webServiceURL": "https://api.poloclub.example/wallet",
  "authenticationToken": "<random ≥16 characters per pass>",
  "sharingProhibited": true
}
```

- **`passTypeIdentifier` + `serialNumber`** are the pass's unique address; `serialNumber` = our `pass.id`.
- **The style** (`generic`, `storeCard`, `eventTicket`, `boardingPass`, `coupon`) sets the field layout. A membership card is `generic` or `storeCard`.
- **`barcodes`** is a static string; Wallet runs no code (see "Wallet and the rotating QR").
- **`locations` / `relevantDate`** surface the pass on the Lock Screen at the gate.
- **`webServiceURL` + `authenticationToken`** turn on push updates.
- **`voided` / `expirationDate`** make Wallet show the pass as invalid.
- **`sharingProhibited`** only hides "Share"; it doesn't stop screenshots.
- A name or other personal data in the pass is one more copy of PII outside the app (and on Apple Watch). Under POPIA prefer a member number over the name, or say so in the consent.

### Built on the server only

The Pass Type ID private key never ships in the app: extracted from the binary, it would let anyone issue "club passes". Same logic as the issuer key.

```
App                                Server
  GET /passes/{id}/pkpass   ───▶   1. check the token, pass is active
                                   2. build pass.json (+ a PCW1 barcode)
                                   3. SHA-1 of each file → manifest.json
                                   4. sign the manifest (Pass Type ID + Apple WWDR)
  ◀── application/vnd.apple.pkpass
  PKPass(data:) → the system add sheet
```

Signing is usually done by a library (e.g. `passkit-generator`) or `openssl smime -sign` with Apple's WWDR intermediate certificate.

### Updates: the Wallet web service + push

1. **Register.** Wallet itself calls `POST {webServiceURL}/v1/devices/{deviceLibraryId}/registrations/{passTypeId}/{serial}` with a `pushToken` and `Authorization: ApplePass <authenticationToken>`.
2. **A change** (revocation, renewal): the server sends an **empty** APNs push to the `pushToken`, topic = `passTypeIdentifier`. The push only wakes Wallet.
3. **What changed:** `GET /v1/devices/{deviceLibraryId}/registrations/{passTypeId}?passesUpdatedSince=<tag>` → serial numbers + a new tag.
4. **The new version:** `GET /v1/passes/{passTypeId}/{serial}` → a freshly signed `.pkpass`.
5. **Removed by the user:** `DELETE …/registrations/…`; Wallet errors arrive at `POST /v1/log`.

Revocation: `voided: true` + a push. It's best effort: the phone must be online and Apple throttles frequent pushes. So at the gate the guard's revocation list decides, not how the pass looks in Wallet.

### A real `WalletService`

```swift
@MainActor
final class PassKitWalletService: WalletService {
    private let library = PKPassLibrary()
    private let api: any APIClient
    private static let passTypeId = "pass.com.antonchuiev.poloclub.member"

    var isAvailable: Bool { PKPassLibrary.isPassLibraryAvailable() && PKAddPassesViewController.canAddPasses() }

    func contains(passId: UUID) -> Bool {
        library.pass(withPassTypeIdentifier: Self.passTypeId, serialNumber: passId.uuidString) != nil
    }

    func add(_ memberPass: MemberPass) async {
        guard let data = try? await api.send(PoloAPI.walletPass(id: memberPass.pass.id)),
              let pass = try? PKPass(data: data)
        else { return }
        if library.containsPass(pass) {
            library.replacePass(with: pass)
        } else {
            await present(PKAddPassesViewController(pass: pass))
        }
    }

    func removeAll() {
        for pass in library.passes() where pass.passTypeIdentifier == Self.passTypeId {
            library.removePass(pass)
        }
    }
}
```

- **`PKPass(data:)`** unpacks the zip and checks the signature; a broken file fails here.
- **`PKAddPassesViewController`** is the system sheet; the user always confirms (`addPasses` asks too).
- **`contains`** asks Wallet itself. That needs the `com.apple.developer.pass-type-identifiers` entitlement with the same Pass Type ID; without it the app can't see its own passes.
- **SwiftUI's `AddPassToWalletButton`** (iOS 16+) takes ready `[PKPass]`: either download the `.pkpass` up front, or keep `PKAddPassButton` and download on tap.
- **Sign-out** removes the pass from this phone. Better to also mark it `voided` on the server: it may be on an Apple Watch, and the app may not be opened.
- **`.PKPassLibraryDidChange`** in `NotificationCenter` refreshes the button if the pass is deleted in Wallet. Apple Watch gets the pass automatically.

### Wallet and the rotating QR

Our QR is safe because the phone signs it with the device key every 30 s. Wallet runs no code, the barcode is static, and push updates are best effort and throttled, so a 30 s refresh isn't possible. Options:

- **a) A separate short-lived `PCW1` token (realistic for an MVP).** A club-signed credential valid for about a day, reissued through the web service. The guard verifies it offline the same way, minus the device signature, and sees a "Wallet" marker. A screenshot works until expiry, mitigated by the short lifetime, anti-passback and an ID check. A phone offline for long → the token expires and the member opens the app with the full QR.
- **b) An NFC pass (`nfc` in `pass.json`, Value Added Services).** Screenshots are useless, but it needs an NFC certificate from a separate application to Apple and certified readers at the gate; the guard's iPhone generally can't act as one.
- **c) Wallet access passes** (like corporate badges), only through Apple's access-control partners; not for an MVP.

For the interview: the primary credential is the rotating in-app QR, which works offline and is bound to the device. Wallet is a convenience with a weaker short-lived token, and the guard can see that. Full screenshot protection in Wallet means NFC, which means an Apple certificate and hardware.

### Production checklist

1. Paid Apple Developer Program.
2. A Pass Type ID and certificate; the private key on the server (HSM / secrets manager).
3. The `pass-type-identifiers` entitlement in the app.
4. An endpoint that builds and signs the `.pkpass`.
5. The Wallet web service (5 endpoints) + APNs with the Pass Type ID certificate.
6. The `PCW1` format and support for it in `PassVerifier`.
7. Revocation: `voided` + push, while the gate's revocation list decides.
8. POPIA: the consent says pass data is copied to Wallet and Apple Watch.

## Decisions & trade-offs

- **A mock behind a protocol, not a half-built real flow.** Without a certificate, a real `.pkpass` can't be produced or added. Faking the bytes would fail Wallet's signature check.
- **The Wallet barcode would be static.** Wallet can't run our device-signing code every 30 s. A Wallet pass would need a different, server-verifiable token: e.g. a short-lived signed barcode updated through the web service, or NFC passes, which need an Apple entitlement. The rotating in-app QR stays the primary credential. We call this out explicitly in the interview.
- **No personal data in defaults.** Only pass ids are stored, and they are cleared on sign-out.

## Gotchas we hit

- `PKPassLibrary.isPassLibraryAvailable()` is the right availability check. The button shouldn't show on devices without Wallet.
- Wallet state must be reset on sign-out, or the next member on the device would see "Added to Wallet".

## Interview questions

1. **What is a `.pkpass` file?**
   A zip bundle: `pass.json` (fields, barcode, style), images, `manifest.json` (SHA-1 hashes of the files) and `signature` (PKCS #7 detached, signed with the Pass Type ID certificate plus Apple's WWDR intermediate).

2. **Why can't the app create and sign a pass locally?**
   The signing certificate's private key must not ship in the app, and you need a paid account to get one. Passes are built and signed on a server.

3. **How do you add a pass from an app?**
   `PKPass(data:)`, then present `PKAddPassesViewController(pass:)`. Or call `PKPassLibrary().addPasses(_:)`, which shows a system confirmation. Check `PKPassLibrary.isPassLibraryAvailable()` and `canAddPasses()` first.

4. **How do Wallet passes get updated?**
   `pass.json` declares a `webServiceURL` and an `authenticationToken`. Wallet registers the device with your server. When the pass changes, the server sends an empty APNs push on the pass type topic. Wallet then asks for the changed serials and downloads the new pass.

5. **How would you revoke a Wallet pass?**
   Update it through the web service (mark it voided, change its fields) and push. Wallet also respects `voided` and `expirationDate`. The gate still needs a server-side or offline revocation list, because a pass on the phone can be outdated.

6. **Could a Wallet pass replace your rotating QR?**
   Not as is. Wallet barcodes are static between updates, so a screenshot would work as long as the pass isn't updated. Options: frequent server-driven updates, NFC passes (an entitlement from Apple), or keep the in-app rotating code as the strong credential and use Wallet for convenience.

7. **How do you design the app so Wallet can be swapped from mock to real?**
   A `WalletService` protocol with the operations the UI needs (available, contains, add, removeAll). Inject the implementation from the composition root. View model tests use a fake.

8. **What do you show if Wallet isn't available?**
   Hide the button. Apple's guidelines say not to show an Add to Wallet button that can't work. Use the system `PKAddPassButton` artwork where you do show it.

9. **Which Apple guidelines apply to the Add to Wallet button?**
   Use the official button (`PKAddPassButton`) or official artwork, don't restyle it, and after adding show a "View in Wallet" or "Added" state instead of the button.

10. **What personal data should a pass contain?**
    The minimum: name and membership tier on the front at most, and nothing like ID numbers. The pass is visible on the lock screen when relevant.

11. **Why Wallet if the app already has a pass? Is it fine to have both?**
    The brief asks for Wallet, and it's faster at the gate: double-click the side button, the pass surfaces on the Lock Screen via `locations`, it reaches Apple Watch with no watch app, and it works without being signed in. It adds no security; it lowers it, since a static barcode is weaker than a rotating one.

    Both are fine if it's **one pass with two channels**, not two passes (airlines and ticketing platforms do this):

    ```
                        pass.id = 42 (one revocation, one log)
                       ┌──────────────┴──────────────┐
       App: PC1 (club signature +            Wallet: PCW1 (club signature,
       phone signature, 30 s)                valid ~1 day, reissued by push)
    ```

    - **Revoking `pass.id`** kills both channels.
    - **Revoking a channel:** the Wallet token has its own `walletTokenId`, so a copy on an old phone or watch can be killed without touching the app.
    - **Anti-passback on `pass.id`** spans both channels: a friend entering with a Wallet screenshot makes the member with the app get `alreadyEntered`. A reason to strengthen the rule (e.g. one entry per day); today it's 10 minutes at one gate.
    - **The channel in the log** (`channel: app | wallet`) for audits and for deciding whether to keep Wallet.
    - **The guard sees the channel:** a "Wallet — weaker pass" marker on the ALLOW screen.

    Three options for the club:
    1. **Wallet as a "card":** status, expiry, member number, surfacing at the gate, no barcode; an `appLaunchURL` button opens the app on the Pass screen. No new risk, but the gate still needs the app.
    2. **Wallet with a short-lived PCW1** (see "Wallet and the rotating QR"): the watch and app-free entry, at the cost of a screenshot that works until expiry. Acceptable if the guards know members by sight.
    3. **Wallet via NFC, the app as a fallback:** the most convenient and the most secure, but it means an Apple certificate, readers and an integration; not an MVP.

    Recommendation: option 1 for the MVP (the brief is covered, the threat model doesn't change). Option 2 when the club asks for a pass on the watch, and only after the log has a channel and tokens can be revoked. Guest passes never go into Wallet in any option.
