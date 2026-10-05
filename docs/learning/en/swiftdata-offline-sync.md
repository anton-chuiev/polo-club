# SwiftData & Offline Sync (outbox, idempotency, conflict resolution)

## In one paragraph

The guard app must keep working with no connectivity. That means two things:

- every scan is **stored locally first** (the outbox) and uploaded later;
- the **revocation list** is cached locally and refreshed when possible.

SwiftData holds both behind a `@ModelActor`. A single-flight `SyncEngine` actor:

1. pulls revocations by cursor,
2. pushes pending scans in batches with idempotency keys,
3. runs on a periodic loop with exponential backoff,
4. publishes reports for the UI.

The member app's caches are simpler (whole-value JSON files or Keychain items) and are covered in [Keychain & Secure Storage](keychain-secure-storage.md).

## How PoloClub uses it

### Schema (`Packages/PoloKit/Sources/PoloData/Persistence/PoloSchema.swift`)

- `PoloSchemaV1: VersionedSchema` with three `@Model` classes:
  - `ScanEventRecord`: `@Attribute(.unique) id` (= idempotency key), `passId?`, `gateId`, `scannedAt`, `decision: ScanDecision` (a Codable enum attribute) and `syncedAt?`. **Records with `syncedAt == nil` are the outbox.**
  - `RevokedPassRecord`: `@Attribute(.unique) passId`.
  - `SyncCursorRecord`: one row with the server revocation cursor.
- `PoloMigrationPlan: SchemaMigrationPlan` exists from day one with no stages, so a future change becomes a migration stage instead of a wipe (`PoloSchema.swift:67`).

### Store and isolation

- `PoloStore` (`PoloStore.swift:5`) is a public `Sendable` struct. It creates the `ModelContainer` (on disk, or in memory with a unique name per test) and hands out repositories.
- `LocalStore` is an internal `@ModelActor actor` (`LocalStore.swift:7`). Every fetch and save goes through it, and **only domain values leave it**. Neither `ModelContext` nor a `@Model` instance crosses an isolation boundary.
- Repositories implement the Domain's protocols: `SwiftDataScanLogRepository`, `SwiftDataRevocationRepository`.

### Outbox writes

- `insertIfAbsent` checks for an existing id and **does not** rely on the `.unique` upsert. An upsert would overwrite the record and reset `syncedAt`, which would mark a synced scan as pending again (`LocalStore.swift:11`).
- `pendingScans(limit:)` returns the oldest first, so the server receives scans in order (`LocalStore.swift:42`).
- `lastAllowedScan(passId:after:)` serves anti-passback. A `#Predicate` can't look inside the Codable `decision`, so the few scans of one pass are filtered in memory (`LocalStore.swift:33`).

### Sync run (`Packages/PoloKit/Sources/PoloData/Sync/SyncEngine.swift`)

`run()` (`SyncEngine.swift:113`) does two steps:

1. **Revocations first**, because they protect the gate and the log can wait.
   - `GET /revocations?since=<cursor>`.
   - `ConflictResolver.resolve` (`ConflictResolver.swift:14`): normally `local ∪ delta`, storing the new cursor. If the server's cursor went **backwards** (its state was reset), it refetches from 0 and *replaces* the local set.
2. **Push the outbox** in batches of 50.
   - `accepted ∪ duplicates` are marked synced. A duplicate means an earlier upload landed but its response was lost.
   - Ids the server left out stay pending, and the loop stops rather than resending forever (`SyncEngine.swift:155`).

Other parts of the engine:

- **Outcome**: `.completed | .offline | .failed(APIError) | .storageFailed`. Counts are kept even when a later step fails (`SyncReport.swift`).
- **Single-flight**: concurrent `syncNow()` calls share the current run (`SyncEngine.swift:55`).
- **Loop**: `start(interval: 30s)`. After failures it waits `RetryPolicy.delay` (60 s doubling, capped at 10 min) (`RetryPolicy.swift:12`). Offline counts as a normal state, not a failure, so it resets the backoff.
- **Triggers**: the periodic loop (while a guard is at a gate), after every recorded scan, and the DEBUG offline toggle.
- **Reports**: `reports()` → `AsyncStream<SyncReport>` per subscriber. The gate banner shows pending/synced. A `.failed(.unauthorized)` signs the guard out.

### Server side of the contract

- `GET /revocations?since=` returns the ids revoked after the cursor plus the current cursor (`MockServer+Routes.swift:233`).
- `POST /scan-events` is append-only and dedups by id: duplicates are reported, not stored twice (`MockServer+Routes.swift:239`).

## Decisions & trade-offs

| Data | Rule | Why |
|---|---|---|
| Revocations | **Server wins**, additive merge by cursor; reset → full refetch | Security data; the server is the authority |
| Scan events | **Append-only**, dedup by idempotency key | A scan is a fact; replays must be harmless |
| Member caches (schedule, updates) | Server list **replaces** the cache | Club-wide, read-only, small |
| Member profile (deferred) | Versioned last-writer-wins | Planned, not in the MVP |

- **SwiftData only where there's querying** (the scan log, pending counts, anti-passback lookups). The member's schedule is a JSON file. A `ModelContainer` for a list that is replaced whole would be overhead.
- **No per-record attempt count.** Nothing read it. Backoff is per engine, based on consecutive failed runs.
- **No `NWPathMonitor`.** The mock's offline mode is invisible to it. The periodic loop plus sync-after-scan cover the demo. A real app would add path-change triggers.
- **Fail closed at the gate.** If the revocations or the scan log can't be read, the gate makes no decision and logs nothing.
- **A scan that couldn't be logged still shows its decision**, flagged "Not saved to the scan log", and isn't synced.

## Gotchas we hit

1. **The `.unique` upsert resets fields.** Inserting a model with an existing unique id *replaces* it in SwiftData, so `syncedAt` went back to `nil`. Fixed by checking existence first.
2. **Migration traps** (found by tests while prototyping manual lookup, which was later dropped):
   - A new **Codable-enum attribute is not filled by lightweight migration**, so existing rows crash on read. Store it as a `String` with a default instead.
   - A `@Model` class **shared by two `VersionedSchema`s breaks one of them**. Redeclare every model in each schema version.
3. **The cursor going backwards** after the in-memory server relaunched left stale revocations. This is now detected and handled by a full refetch that replaces the local list.
4. **Parallel tests sharing one in-memory store.** Giving each `ModelConfiguration` a unique name keeps them apart (`PoloStore.swift:11`).

## Interview questions

1. **What is the outbox pattern?**
   Write every outgoing change to durable local storage first, in the same place as the local state, then upload it asynchronously and mark it sent. The user's action never waits for the network, and nothing is lost if the app dies.

2. **What makes an upload idempotent here?**
   Each `ScanEvent` has a client-generated UUID. The server stores by id and reports re-sent ids as `duplicates`. The client treats duplicates as synced, so a lost response or a retry can't create two records.

3. **How does cursor-based sync work, and what if the cursor goes backwards?**
   The client stores the server's last cursor and asks for changes `since` it. The server returns new items plus its current cursor. A cursor lower than ours means the server's history was reset. Then we fetch everything from 0 and replace the local set instead of merging.

4. **Why is `ModelContext` behind an actor?**
   `ModelContext` and `@Model` objects aren't `Sendable` and belong to one isolation context. `@ModelActor` gives the actor its own context on its own executor. Exposing only domain structs keeps Swift 6 strict concurrency happy and the layers clean.

5. **What does `@Attribute(.unique)` do on insert?**
   It enforces uniqueness by **upserting**: inserting an object with an existing unique value overwrites the stored one. That is great for caches, dangerous for append-only logs with mutable status fields.

6. **How do you plan for schema migrations from day one?**
   Wrap the models in a `VersionedSchema` and pass a `SchemaMigrationPlan` (even an empty one) to the container. A change then becomes V2 plus a lightweight or custom stage. Redeclare all models in each version, and give new attributes defaults.

7. **Why can't a `#Predicate` filter on `decision`?**
   It's a Codable enum stored as a composite or transformable attribute. Predicates support scalar key paths. You either flatten it to a scalar column or filter in memory on a narrowed fetch.

8. **What's single-flight sync, and why does it matter?**
   Only one run at a time. Callers who arrive during a run await its result. Without it, a timer tick and a manual "Sync now" could upload the same batch twice. That's harmless thanks to idempotency, but wasteful and confusing in the UI.

9. **How does the backoff work, and why is offline not a failure?**
   60 s after the first failure, doubling, capped at 10 min, reset after a success. Offline is the normal state for a gate. Backing off then would delay the first upload after reconnecting.

10. **Server wins vs last-writer-wins vs append-only: when to use each?**
    - Server wins: authoritative or security data (revocations).
    - Append-only: immutable facts (scans, audit logs).
    - LWW with versions: user-editable records where the latest edit should win and conflicts are rare.

11. **How do you test a periodic loop without waiting?**
    Inject the sleep. `ManualSleeper` records the requested durations and parks until `advance()`, so the test asserts the delays (backoff) and steps the loop deterministically.

12. **What happens if an upload partially succeeds?**
    Only ids in `accepted ∪ duplicates` (and in this batch) are marked synced. The rest stay pending and the run stops, so it never spins resending the same batch.

13. **SwiftData vs Core Data vs a JSON file: how did you choose?**
    SwiftData where we need queries and partial updates (scan log, pending counts). A JSON file for a small list that is always replaced whole. Core Data would work too, but SwiftData fits Swift 6 and `@ModelActor`. Its maturity issues (migrations, predicates) are known and were tested around.
