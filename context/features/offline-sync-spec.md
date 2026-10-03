# Feature 3 — Offline Sync

## Goal

Give the guard device a local, durable source of truth so a scan never depends on connectivity: the revocation list is cached on device, every scan is written locally first, and a `SyncEngine` pulls revocations and pushes pending scans whenever it is asked to (or on a timer). No UI in this feature — the scan log screen, sync banner and Offline toggle are feature 6.

## Package layout

No new targets. SwiftData lives in `PoloData`; repository protocols in `PoloDomain`.

```
Packages/PoloKit/
  Sources/PoloDomain/   ScanLogRepository, RevocationRepository, ScanLogEntry
  Sources/PoloData/
    Persistence/        @Model types, PoloStore (ModelContainer factory), LocalStore (@ModelActor)
    Repositories/       SwiftDataScanLogRepository, SwiftDataRevocationRepository
    Sync/               SyncEngine, SyncReport, ConflictResolver, RetryPolicy
  Tests/PoloDataTests/  Persistence/, Repositories/, Sync/
```

`@Model` types are `internal` to `PoloData` and never cross its boundary — repositories map them to domain structs.

## Domain additions (PoloDomain)

- `ScanLogEntry` — `event: ScanEvent`, `syncState: .pending | .synced(at: Date)`. What the guard's log screen (6) lists.
- `protocol ScanLogRepository: Sendable`
  - `record(_ event: ScanEvent) async throws` — local write, never touches the network;
  - `recent(limit: Int) async throws -> [ScanLogEntry]` — newest first;
  - `pendingCount() async throws -> Int`.
- `protocol RevocationRepository: Sendable`
  - `revokedPassIds() async throws -> Set<UUID>` — what the gate passes to `PassVerifier.verify(_:at:revokedPassIds:)`.

## Persistence (PoloData)

- `@Model ScanEventRecord` — `@Attribute(.unique) id: UUID` (the idempotency key), `passId`, `gateId`, `scannedAt`, `decision: ScanDecision` (Codable attribute), `syncedAt: Date?` (`nil` = pending → this *is* the outbox).
- `@Model RevokedPassRecord` — `@Attribute(.unique) passId: UUID`.
- `@Model SyncCursorRecord` — single row: `revocationCursor: Int`.
- `PoloStore(inMemory: Bool)` — builds the versioned schema + `ModelContainer`; in-memory for tests and previews.
- `LocalStore` — `@ModelActor` actor owning a `ModelContext`; all reads/writes go through it, so `ModelContext` never crosses an isolation boundary (Swift 6 strict concurrency). Repositories are thin `Sendable` structs over it.

Scans are append-only: a record is inserted once and only `syncedAt` changes afterwards.

## Sync (PoloData)

`SyncReport` (PoloData, since it carries `APIError`) — `revocationsAdded: Int`, `eventsUploaded: Int`, `outcome: .completed | .offline | .failed(APIError)`; the engine never throws for "no network".

`SyncEngine` actor, depends on `APIClient` + `LocalStore` + an injected `Clock`:

- `syncNow() async -> SyncReport` — **single-flight** (same pattern as `AuthSession`): concurrent callers await the run in progress.
  1. **Pull revocations:** `GET /revocations?since=<cursor>` → `ConflictResolver` merges → store set + new cursor.
  2. **Push outbox:** pending records oldest first, in batches of `batchSize` (default 50) → `POST /scan-events` → ids in `accepted` **or** `duplicates` are marked synced (a duplicate means an earlier upload landed but the response was lost). Ids in neither stay pending.
  - Revocations go first: they protect the gate; the log can wait.
- `start(interval:)` / `stop()` — periodic loop on the injected clock (default 30 s), plus `syncNow()` is called by the app right after `record` (feature 5/6 wiring).
- Errors:
  - `.offline` → stop the run quietly, `outcome: .offline`, nothing marked;
  - `.unauthorized` → `outcome: .failed(.unauthorized)`; the coordinator routes to sign-in (feature 5);
  - `.server(5xx)` / `.transport` → `outcome: .failed`, next periodic attempt delayed by `RetryPolicy` (exponential backoff with cap, computed from consecutive failed runs — pure, no sleeping in tests);
  - `.decoding` / 4xx on upload → `outcome: .failed`, records stay pending (never dropped — a scan log is evidence).

### Conflict resolution (`ConflictResolver`, pure functions)

| Data | Rule |
|---|---|
| Revocations | **Server wins.** Additive merge of `passIds`, store server cursor. If the server cursor is *lower* than the local one (server state was reset — e.g. the in-memory mock relaunched), refetch from `since=0` and **replace** the local set. |
| Scan events | **Append-only**, dedup by idempotency key on the server; client treats `duplicates` as synced. |
| Member profile | Versioned last-writer-wins — **deferred to feature 8** (no profile write endpoint or `version` field exists yet). |

## Implementation notes (decided while building)
- `PoloStore` is a public struct (`init(inMemory:)`) wrapping the container and the internal `LocalStore` actor; it hands out `scanLog` / `revocations` repositories and is passed to `SyncEngine`. The `ModelContainer` itself never leaves `PoloData`.
- A `VersionedSchema` (`PoloSchemaV1`) + empty `SchemaMigrationPlan` from day one, so a later model change is a migration stage, not a wipe.
- `ScanDecision` is stored directly as a Codable attribute (no flattened strings — nothing filters on it).
- `record` checks for an existing id instead of relying on the `.unique` upsert, which would reset `syncedAt` on a re-record.
- No per-record `attemptCount`: nothing read it. Backoff is engine-level, from consecutive failed runs (`RetryPolicy` 60 s doubling, cap 10 min); offline resets it to the normal interval.
- If an upload response leaves some ids out, they stay pending and the run stops rather than resending the same batch in a loop.
- Single-flight is tested by its invariant — concurrent `syncNow()` calls upload each scan exactly once — which holds under any interleaving. The loop is tested with a `ManualSleeper` that records requested delays and parks until advanced.
- In-memory stores get a unique configuration name so parallel tests don't share one.

## Out of scope
- UI: scan log, sync banner, Offline toggle (feature 6). Manual plate/ID lookup moved past the MVP (backlog).
- Gate scanning and wiring `syncNow()` into the guard app (feature 5).
- Member-side cache (profile, events, announcements) — added by the features that introduce those screens.
- `NWPathMonitor` connectivity triggers — the mock server's offline mode is invisible to it; the periodic loop + manual sync cover the demo.

## Tests (Swift Testing)

All with an in-memory `ModelContainer` and an `APIClient` stub returning real wire JSON (existing `StubbedClient`), plus one integration test against `MockServer`. Time via an injected test clock — no sleeping.

- **Repositories:** `record` → appears in `recent` as pending, `pendingCount` = 1; recording the same id twice stores it once; mapping record ↔ `ScanEvent` round-trips both decisions.
- **ConflictResolver:** additive merge; cursor regression → replace from 0; empty delta keeps cursor.
- **SyncEngine:**
  - pulls revocations with the stored cursor, then uploads pending scans; both marked synced;
  - `duplicates` marked synced; ids missing from the response stay pending;
  - offline → nothing marked, `outcome: .offline`, cursor unchanged;
  - 5xx → `.failed`, records kept;
  - batches: 120 pending → 3 requests of ≤ 50;
  - concurrent `syncNow()` calls → one request pair (single-flight, released via `Barrier`).
- **RetryPolicy:** delays grow exponentially and cap.
- **Integration:** record scans while `MockServer.setOffline(true)` → sync reports offline → go online → sync uploads all; server `revoke(passId:)` → after sync `revokedPassIds()` contains it.

## Done when
- PoloKit tests are green on the iOS 26.2 simulator (run from `Packages/PoloKit`); both app schemes still build and test.
