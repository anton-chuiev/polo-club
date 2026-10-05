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

### What a real implementation would do

1. Server: build a `.pkpass` for the member's pass:
   - `pass.json` with `passTypeIdentifier`, `teamIdentifier`, `serialNumber` = pass id, a barcode, colours, `relevantDate`/locations;
   - sign the manifest with the Pass Type ID certificate (PKCS #7 detached signature).
2. App: download it, then `PKPass(data:)`, then present `PKAddPassesViewController`. Or add silently with `PKPassLibrary.addPasses` (the user still sees a system prompt).
3. Updates: implement the **PassKit web service** (register device, get updated serials, return the latest pass) and send APNs pushes with the pass type topic. Wallet then refreshes the pass, e.g. on revocation.
4. `PKPassLibrary.containsPass` / `passes()` answer "already added" instead of local flags.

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
