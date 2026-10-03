# Polo Club — Project Overview

## Purpose

Interview showcase for a StartupSoft short-term iOS role: an MVP for a private polo club that manages access for different user groups through digital passes, plus schedules, calendars and club updates. Two iOS apps share one codebase:

- **PoloMember** — member-facing app (8 screens): sign-in, POPIA consent, profile/KYC, digital pass + Apple Wallet, schedule, calendar, updates, guest sponsorship (+ privacy settings).
- **PoloGuard** — gate guard scanning tool. **Offline scanning is the critical requirement**: a guard must validate passes with no connectivity and sync the scan log later.

There is no real backend and no paid Apple Developer account. Everything runs on a stateful in-process mock server; demo runs on the simulator and on a physical iPhone (free provisioning).

## Tech Stack

| Area | Choice |
|---|---|
| UI | SwiftUI, Liquid Glass on iOS 26 (material fallback on 17–18) |
| Min iOS / Swift | iOS 17.0 / Swift 6 |
| Architecture | Clean Architecture (Presentation/Domain/Data) + MVVM + Coordinator |
| State | `@Observable` view models, `@MainActor` |
| Persistence | SwiftData (offline cache, outbox) |
| Networking | `URLSession` + `APIClient` protocol; backend = `MockURLProtocol` → `MockServer` actor |
| Security | CryptoKit Ed25519 signed pass tokens, rotating QR (30s window) |
| QR | CoreImage `CIQRCodeGenerator`; scanning via VisionKit `DataScannerViewController` (AVFoundation fallback) |
| Wallet | PassKit (`PKAddPassButton`, `PKAddPassesViewController`) behind a `WalletService` protocol — mocked, signing needs a paid account |
| Calendar | EventKit |
| Push / deep links | `UNUserNotificationCenter`, `xcrun simctl push` with `.apns` fixtures, `poloclub://` URL scheme |
| Tests | Swift Testing; XCUITest smoke flows |
| Dependencies | None (Apple frameworks only) |

## Repository Layout

```
polo-club/
  CLAUDE.md, context/, docs/, .claude/
  PoloClub.xcodeproj            Xcode project (repo root; context/ and docs/ shown as non-target folders)
  PoloMember/  PoloMemberTests/  PoloMemberUITests/
  PoloGuard/   PoloGuardTests/   PoloGuardUITests/
  Packages/PoloKit/             local SPM package (shared code)
```

### PoloKit modules (planned)

| Module | Responsibility |
|---|---|
| `PoloDomain` | Entities (Member, Pass, Event, Announcement, ScanEvent, Consent, Sponsorship), repository protocols |
| `PoloSecurity` | `PassToken` sign/verify, rotation window, clock skew; QR generation |
| `PoloData` | `APIClient`, endpoints, DTOs + mapping, SwiftData models, Outbox, SyncEngine, ConflictResolver, repositories |
| `PoloMockServer` | `MockURLProtocol`, `MockServer` actor (state, latency, error injection, offline mode), JSON fixtures |
| `PoloDesign` | Design tokens, `GlassCard` with fallback, shared components |

### App module structure

Layer-first, as in rick-verse: `App/` (AppContainer, AppCoordinator, deep links), `Presentation/<Feature>/` (views, view model, coordinator). Apps don't contain Data/Domain code — it comes from PoloKit.

## Key Domain Rules

- **Pass token**: `{passId, memberId, kind (member/guest), validFrom, validUntil, window, nonce}` signed with Ed25519. QR rotates every 30s; guard accepts current window ± 1 (clock skew).
- **Offline validation** (guard): verify signature with the club public key → check validity window → check local revocation list → check pass kind rules (guest pass valid only for its date). Result ALLOW/DENY with a reason.
- **Outbox**: every scan becomes a `ScanEvent` with an idempotency key, stored locally first, uploaded when online.
- **Conflict resolution**: revocations — server wins; scan events — append-only, dedup by idempotency key; member profile — versioned last-writer-wins.
- **Consent (POPIA)**: versioned consent record (purposes, version, timestamp). ID number, plates and photo collected only after consent; consent can be withdrawn; data can be exported.
- **Sponsorship**: a member can sponsor a limited number of guests per month; each guest gets a date-bound guest pass.

## Use Case Convention

Add a use case only when it orchestrates something (several repositories, business rules). Otherwise the view model calls the repository directly.
