# QR Generation & Scanning (CoreImage, VisionKit, AVFoundation)

## In one paragraph

The member app **renders** a QR every 30 seconds from a signed string. The guard app **scans** it with the camera. Rendering uses CoreImage's built-in `CIQRCodeGenerator`. Scanning prefers VisionKit's `DataScannerViewController`, Apple's ready-made live scanner with highlighting, and falls back to an AVFoundation capture session with `AVCaptureMetadataOutput` where VisionKit isn't supported or available. The simulator has no camera, so the guard app has a DEBUG "Simulate scan" menu that produces real signed payloads.

## How PoloClub uses it

### Generation (member side)

`QRCodeGenerator` (`Packages/PoloKit/Sources/PoloSecurity/QRCodeGenerator.swift:7`):

- `CIFilter.qrCodeGenerator()` with `message = Data(string.utf8)` and `correctionLevel = "M"` (about 15% damage recovery).
- The output is a tiny image (one pixel per module), scaled up with a `CGAffineTransform` by `scale` (10 pixels per module), then turned into a `CGImage` with a **reused** `CIContext`. Creating a `CIContext` is expensive, so the generator keeps one.
- In SwiftUI: `Image(cgImage, scale: 1, label:)` + `.interpolation(.none)` + `.resizable()` keeps the module edges crisp (`PoloMember/Presentation/Pass/PassCodeView.swift:14`).
- A white background and padding give the quiet zone that QR codes need, in dark mode too (`PassCodeView.swift:28`).
- `PassViewModel` signs and renders **once per window and credential** and caches the result outside observation (`PoloMember/Presentation/Pass/PassViewModel.swift:45,134`). A `TimelineView(.periodic(from: .now, by: 1))` drives the countdown ring (`ReadyPassView.swift:12`).
- Screen brightness goes to full while the QR is visible and is restored on disappear or when the app goes to the background (`FullBrightness.swift`). The screen comes from the active window scene, because `UIScreen.main` is deprecated.

### Scanning (guard side)

`QRScannerView` (`PoloGuard/Presentation/Gate/Scanner/QRScannerView.swift:8`) picks a path:

1. No camera (`AVCaptureDevice.default(for: .video) == nil`, e.g. the simulator) → "Use Simulate scan".
2. Camera permission: `AVCaptureDevice.authorizationStatus`. If it is `.notDetermined`, the view calls `requestAccess` in `.task`. If it is denied, the view explains and offers "Open Settings".
3. Authorized:
   - `DataScannerViewController.isSupported && isAvailable` → `DataScannerView`;
   - otherwise → `CaptureScannerView`.

`DataScannerView` (`Scanner/DataScannerView.swift:6`) is a `UIViewControllerRepresentable`:

- `recognizedDataTypes: [.barcode(symbologies: [.qr])]`, `recognizesMultipleItems: false`, `isHighlightingEnabled: true`.
- `updateUIViewController` starts or stops scanning from `isActive`. Scanning pauses while a result is on screen.
- The delegate `dataScanner(_:didAdd:allItems:)` takes the first barcode's `payloadStringValue`.

`CaptureScannerView` (`Scanner/CaptureScannerView.swift:5`) is the fallback:

- A `UIView` whose `layerClass` is `AVCaptureVideoPreviewLayer`.
- An `AVCaptureMetadataOutput` with `metadataObjectTypes = [.qr]` and its delegate on the main queue.
- `startRunning()` blocks, so it runs on a private serial queue.

Other pieces:

- `NSCameraUsageDescription` is set through the `INFOPLIST_KEY_NSCameraUsageDescription` build setting.
- `GateViewModel.handleScan` ignores scans while a result is on screen or being verified (`GateViewModel.swift:51`). That debounces the scanner, which reports the same code many times.
- Haptics: `.sensoryFeedback(trigger: viewModel.state)` gives `.success` for ALLOW and `.error` for DENY (`GateView.swift:37`).

### DEMO: Simulate scan

`DemoScanGenerator` (`Packages/PoloKit/Sources/PoloMockServer/DemoScanGenerator.swift:9`) builds a real signed payload per scenario: valid, guest, screenshot, forgedIssuer, otherDevice, revoked, expired. The guard then runs exactly the same verification as for a camera scan.

## Decisions & trade-offs

- **VisionKit first.** It handles the camera, focus, highlighting and guidance with very little code. It needs iOS 16+ and a device with the Neural Engine (A12+). It can also be unavailable at runtime (restrictions, camera in use), so both `isSupported` and `isAvailable` are checked.
- **AVFoundation fallback** for unsupported devices. It is more code, but works everywhere a camera exists.
- **Correction level M.** H tolerates more damage but makes the code denser. The payload is about 300+ characters (two signatures + claims), and a denser code is harder to read from a glossy phone screen. M is the balance.
- **Short claim keys and base64url** keep the payload, and therefore the QR version (size), as small as possible.
- **No QR rendering per frame.** Signing and rendering happen once per window.

## Gotchas we hit

- `DataScannerViewController` reports a recognised item repeatedly. Without the state guard, one code would produce several decisions and log entries.
- `startRunning()` on the main thread freezes the UI. It is moved to a serial queue, and `AVCaptureSession` is kept in an `@unchecked Sendable` wrapper with the invariant documented.
- The simulator has no camera, so all scan scenarios were verified on a physical iPhone XR (iOS 18.7, free provisioning) against a throwaway Mac tool that displayed live `DemoScanGenerator` codes.
- A dark-mode QR with a dark background doesn't scan. It always sits on white.

## Interview questions

1. **How do you generate a QR code on iOS without dependencies?**
   `CIFilter.qrCodeGenerator()`: set `message` (as `Data`) and `correctionLevel`, scale `outputImage` with an affine transform, render through a `CIContext` into a `CGImage`, and display it without interpolation.

2. **Why does the scaled QR look blurry, and how do you fix it?**
   The filter outputs one pixel per module. Smooth upscaling blurs the edges. Scale with an integer transform before rasterising, and use `.interpolation(.none)` in SwiftUI.

3. **What are the QR error correction levels?**
   L (~7%), M (~15%), Q (~25%), H (~30%) of codewords recoverable. Higher levels make the code denser (a higher version) for the same payload.

4. **`DataScannerViewController` vs `AVCaptureMetadataOutput`?**
   DataScanner is a high-level live scanner with UI and highlighting, from iOS 16 on supported devices. AVCapture is low-level, gives full control, works on every device with a camera, and needs manual session and preview management.

5. **What's the difference between `isSupported` and `isAvailable`?**
   `isSupported` is about the hardware and OS. `isAvailable` is about runtime conditions: camera permission, restrictions, the camera being in use.

6. **Why must `AVCaptureSession.startRunning()` be off the main thread?**
   It's a blocking call that can take hundreds of milliseconds. Apple recommends a dedicated serial queue for session control.

7. **How do you stop duplicate scans?**
   Gate on state. Accept a payload only while in `.scanning`, and pause the scanner while a result shows (`isActive`). Re-arm it on "Next scan".

8. **How do you handle camera permission well?**
   Check `authorizationStatus`. Request only when `.notDetermined`. For denied or restricted, explain why the camera is needed and deep-link to Settings. Set a clear `NSCameraUsageDescription`.

9. **How do you test scanning without a camera?**
   Separate payload handling from capture. `handleScan(_ payload:)` is unit-tested with crafted payloads. A DEBUG generator produces real signed codes for the simulator, and real-device checks cover the camera path.

10. **Why raise the screen brightness for the member's QR?**
    Scanners read high-contrast codes faster and more reliably. Restore the previous brightness on disappear or background, so the app doesn't leave the screen at 100%.

11. **What limits how much data a QR can hold, and how did you keep it small?**
    Version (grid size) × error correction level × encoding mode. Byte mode on UTF-8 is the least efficient. We used short JSON keys, base64url without padding and compact Ed25519 signatures.
