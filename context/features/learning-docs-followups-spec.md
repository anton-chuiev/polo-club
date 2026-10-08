# Learning Docs Follow-ups

## Goal

Extend the learning docs (feature 15) with answers to follow-up interview questions raised while studying them. Docs only: no source code changes, no tests.

## New topics

| # | File (EN + RU) | Covers |
|---|---|---|
| 14 | `pass-qr-walkthrough.md` | One pass end to end, line by line: device key → `/passes/credential` → `PassIssuer`; `ReadyPassView` → `PassViewModel.code(at:)` → `PassPresenter` → `PresentationToken` → `QRCodeGenerator`; `QRScannerView` → `DataScannerView` → `GateViewModel` → `GateDecision` → `PassVerifier` → scan log. Ends with an attack table, the chain of trust and "Questions & limitations" (why the member app holds the issuer key, `PC1` versioning and rollout, trusting the guard's clock) |
| 15 | `pivot-events-venues.md` | Thought experiment: the club becomes a chain of hotels and villas for events. Security model flips (Wallet / App Clip first, single-use tickets need shared state between gates), contextual credential (event, venue, zones), per-venue keys with `kid`, app changes, POPIA for third-party guest data, stays / changes / new |

Both READMEs list topics 14 and 15 and note that they don't follow the five-section structure.

## Extended topics

- `swiftui-architecture.md`: Q7 caveat on `navigationDestination(for: UUID.self)`; Q12 expanded (cache keyed by window + credential, `@ObservationIgnored`, deterministic Ed25519, push vs pull); new Q14 (closures vs repository protocols, coordinator delegate, comparison table), Q15 (`AppCoordinator` scope and how to split it), Q16 (`.task(id: route)` vs `didSet`), Q17 (`let` vs `@State` for a shared view model, local `@Bindable`).
- `passkit-wallet.md`: "How it would work in production" replaces the short real-implementation list — `.pkpass` anatomy, server-side signing, the Wallet web service + push, a real `PassKitWalletService`, Wallet vs the rotating QR (`PCW1`, NFC, access passes), production checklist; new Q11 (one pass, two channels; three options for the club).
- `popia-privacy.md`: "POPIA in five minutes" — what it is, the eight conditions mapped to PoloClub, marketing opt-in, penalties, lawful bases beyond consent; new Q13–15 (lawful bases, a 30-second pitch, POPIA vs GDPR).

## Notes

- `path:line` references checked against `main` on 2026-10-06.
- Not verified against primary sources: the Wallet web service endpoints and `PKPassLibrary` / `AddPassToWalletButton` signatures (Apple docs MCP returned only the pass field list), and POPIA dates and penalty figures.
- Minimum iOS stays 17.0 (considered 18: same supported iPhones, but no change was wanted).
