# Feature 6 — Guard Log & Sync

## Goal

Let the guard see and trust the offline path: a scan log with pending/synced state, a sync banner, a DEBUG Offline toggle to show it live, and anti-passback decided from the local log. Carry-overs from feature 5: denied scans keep their pass id, `SyncEngine` publishes run reports, and a session the server rejects signs the guard out on any sync run.

Manual lookup by plate/ID was planned here and dropped from the MVP (not in the brief, online-only, it needed a SwiftData migration). Its design and the migration findings are in the backlog's "After the MVP" section.

## PoloKit

- **`AccessDecision.deny(DenyReason, pass: Pass?)`**. `PassVerifier` sets `pass` once the issuer signature holds (wrong device, stale code, not yet valid, expired, revoked): the bytes are club-signed, so the pass is genuine even when this presentation isn't. Unreadable or forged codes keep `nil`. `AccessDecision.pass` reads it for both cases.
- **`DenyReason.alreadyEntered`** — anti-passback, checked after the verifier.
- **`GateDecision` (use case, `PoloDomain`)**: revocation list → `PassVerifying.verify` → for an allow, `ScanLogRepository.lastAllowedScan(passId:after: now − window)`; a hit becomes `.deny(.alreadyEntered, pass:)` with `GateVerdict.earlierEntry`. Default window 10 min, injected.
  - `PassVerifying` is a domain protocol so the use case can live in `PoloDomain` (which doesn't depend on `PoloSecurity`); `PassVerifier` conforms.
  - Fails closed: an unreadable revocation list **or** scan log throws `GateDecisionError.localDataUnavailable` — no decision.
- **`ScanLogRepository.lastAllowedScan(passId:after:)`**: SwiftData fetches the pass's scans after the date, newest first; allowed ones are picked in memory because a `#Predicate` can't look inside the Codable `decision`. Scans of one pass in 10 minutes are few.
- **`SyncEngine.reports()`**: a fresh `AsyncStream<SyncReport>` per subscriber (buffering newest 1), removed on termination. One shared stream wouldn't do: cancelling its iteration finishes it for good, and the gate screen subscribes again after sign-out/in. Each run publishes once — callers that join a run in progress (single-flight) don't publish again.

## PoloGuard

```
Presentation/Gate/              GateView, GateViewModel, ScanResultContent/View, DemoMenu (was SimulateScanMenu)
Presentation/Gate/SyncStatus/   SyncStatusViewModel, SyncBannerContent, SyncBanner
Presentation/ScanLog/           ScanLogView, ScanLogViewModel, ScanLogRowContent
```

- **`GateViewModel`** decides through `GateDecision`, logs `passId: verdict.decision.pass?.id`, then syncs. States: `.scanning`, `.verifying`, `.decided(GateVerdict, isLogged:)`, `.cannotVerify` (was `.revocationListUnavailable`). It no longer handles `.unauthorized`.
- **`SyncStatusViewModel`** follows `reports()` for as long as the gate is on screen (`.task`). Each report → `Status(outcome, pendingCount, reportedAt)` for the banner; `.failed(.unauthorized)` → `onUnauthorized` (coordinator signs out) and stops. This covers timer runs, scan-triggered runs and the Offline toggle alike, and replaces the check that lived in `GateViewModel`.
- **Sync banner** (`SyncBannerContent`), top of the gate, hidden until the first report:
  - completed, nothing pending → "Synced" + time;
  - completed with scans recorded during the run → "Syncing", "N scans waiting to upload.";
  - offline → "Offline · N pending", "Scanning works offline…" — a normal state, not an error;
  - failed / storage failed → "Sync failed", "N scans waiting… Retrying automatically.".
- **Result screen**: "Already entered" shows the reason plus "Entered at 14:02 · main-gate." from `earlierEntry`; `.cannotVerify` reads "Pass data unavailable".
- **Scan log**: toolbar button → sheet with the newest 100 scans (`ScanLogRowContent`: reason as title, time · gate · `Pass A1B2C3D4` or "Unknown pass", synced/pending icon). Loads on open and on pull-to-refresh. The camera pauses while the sheet is up.
- **Demo menu (DEBUG)**: Simulate scan scenarios plus a "Server offline" toggle. `DemoControls.setServerOffline` calls `MockServer.setOffline` (the real `URLError` → `APIError.offline` → `SyncReport.offline` path) and then `syncNow()`, so the banner changes at once and pending scans upload without waiting for backoff. The toggle reads the server's state on appear — the server outlives the gate screen. Airplane mode does nothing to the in-process server, hence the toggle.

## Tests (Swift Testing)

- **PoloKit (+10, 112 total)**:
  - new `PoloDomainTests` target — `GateDecision`: first entry allowed; revocations passed to the verifier; re-entry refused with the earlier entry; the query looks back exactly one window; denials skip the log; unreadable revocations or log fail closed;
  - `lastAllowedScan`: newest allowed after the date; denied scans, other passes and scans at/before the date don't count;
  - `reports()`: every subscriber gets each run's report;
  - `PassVerifierTests` now assert the pass on genuine denials and `nil` on unreadable/forged ones.
- **PoloGuardTests (39 test functions, +16)**: `GateViewModel` (genuine denials keep the pass id, forged codes don't, anti-passback inside/outside the window, fail closed on either store), `SyncStatusViewModel` (status per report, missing count, sign-out stops following, other failures keep the session), `SyncBannerContent`, `ScanResultContent` (re-entry line), `ScanLogViewModel`, `ScanLogRowContent`.

## Findings / follow-ups

- Anti-passback is per device: other gates' scans aren't pulled. Next step would be pulling recent allowed entries during sync.
- Dropped manual lookup surfaced two SwiftData migration traps, kept in the backlog entry: a new Codable-enum attribute isn't filled by lightweight migration (crash on read — store a `String` with a default), and a model class shared by two schema versions breaks the other version (redeclare every model per version).
- The full gate flow was checked by hand in the simulator: re-entry refused, Offline toggle → banner + pending scans, back online → synced. `ios-simulator` MCP couldn't connect, so UI wasn't driven by the agent; banner variants were checked through Xcode previews.
