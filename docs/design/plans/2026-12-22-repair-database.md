# Repair Database Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in one session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Launch runs the full open-time pass only when the database needs it, and Settings > Data > Data tools > Repair database runs everything on demand.

**Architecture:** `_beforeOpen` becomes a decision: compare the live structure with an expected one, compare a stamp, look for an owed mark, and run today's body only if one of them asks for it. Data repairs move into one function that imports, downloads and sync call when they finish. A repair service runs file check, backup, full pass and after-sync repairs, and a page shows its report.

**Tech Stack:** Flutter, Riverpod, drift 2.35, SQLite.

**Spec:** [2026-12-22-repair-database-design.md](../specs/2026-12-22-repair-database-design.md). Issue: #6053, release v1.8.9.

## Global Constraints

- A database that opens today must never fail to open because a check was skipped. If the check throws, run the full pass.
- The repair must not undo a choice the diver made. `ComputerGearDiveHeal` and a whole-library `clearTransmitterLabelTankNames` are never run by the button.
- The full pass keeps today's steps in today's order.
- The headless isolate runs the pass only on a structure difference; it never saves a stamp and never acts on or clears an owed mark.
- Files under `lib/core/database/` stay Flutter-free (`tool/perf/db_bench.dart` runs on the plain Dart VM) and under 800 lines.
- No em-dashes, no emojis, no mention of any AI tool, in code, docs, commits or the PR.
- Every new string is translated in all ARB files under `lib/l10n/arb/`.
- Colours, type, spacing and radii come from `docs/developer/ui-conventions.md`.
- Run only the test files written or changed, by path. Never a folder.
- Schema version: 463 if still free when Task 2 starts, else the next number no open PR claims.

## Review Focus

1. **An old library that upgrades to a slightly different structure** (a type or NOT NULL spelled another way): opens normally, and does not run the full pass at every launch. Task 3.
2. **The app is killed in the middle of a repair:** the next launch finishes it. Task 7.
3. **An import cancelled or failed half way:** the dives that did arrive are still repaired. Task 5.
4. **The library is swapped while repairs run** (a restore, or a sync that adopts): no crash, and the new library is not marked as repaired. Task 5.
5. **The background worker holds the write lock when a repair step starts:** that step is marked failed, the others still run. Task 7.

## Files

| File | Responsibility |
| --- | --- |
| `lib/core/database/open_check/expected_structure.dart` | What the code expects: drift's tables plus the raw list, and the leftovers list |
| `lib/core/database/open_check/structure_check.dart` | Reads the live structure and returns the differences |
| `lib/core/database/open_check/open_check_store.dart` | Stamp and owed mark, read and written |
| `lib/core/database/tables/open_check_tables.dart` | The `open_check` table |
| `lib/core/database/migrations/helpers/open_check_migrations.dart` | Its rung and backstop |
| `lib/core/database/migrations/before_open_decision.dart` | `_beforeOpen`: decide, then run what is needed |
| `lib/core/database/data_repairs.dart` | The data repairs, one function with counts |
| `lib/core/services/database_repair/repair_debt.dart` | Marks repairs as owed and settles them |
| `lib/core/services/database_repair/peer_row_repairs.dart` | The after-sync repairs, moved out of `SyncService` |
| `lib/core/services/database_repair/database_repair_service.dart` | What the button runs, and its report |
| `lib/features/settings/presentation/providers/repair_database_providers.dart` | Page state |
| `lib/features/settings/presentation/pages/repair_database_page.dart` | The page |

---

### Task 1: Compare the structure

**Files:**
- Create: `lib/core/database/open_check/expected_structure.dart`, `lib/core/database/open_check/structure_check.dart`
- Test: `test/core/database/open_check/expected_structure_test.dart`, `test/core/database/open_check/structure_check_test.dart`

**Interfaces:**
- Produces:

```dart
typedef ColumnShape = ({String type, bool notNull, int primaryKey});

class DatabaseStructure {
  const DatabaseStructure({required this.tables, required this.indexes, required this.triggers});
  final Map<String, Map<String, ColumnShape>> tables;
  final Set<String> indexes;
  final Set<String> triggers; // change log triggers left out
}

enum StructureProblem { missingTable, missingColumn, changedColumn, missingIndex, missingTrigger, leftover }

class StructureDifference {
  const StructureDifference(this.problem, this.name); // name: 'dives' or 'dives.notes'
}

const Set<String> kRawIndexes, kRawTriggers;
const Map<String, Map<String, ColumnShape>> kRawTables;   // dive_profile_series_history
const Set<String> kLeftoverStructure;                     // 'table' or 'table.column'

DatabaseStructure expectedStructure(AppDatabase db);
Future<DatabaseStructure> readStructure(DatabaseConnectionUser db);
List<StructureDifference> compareStructure(DatabaseStructure expected, DatabaseStructure live);
Future<List<StructureDifference>> findStructureDifferences(AppDatabase db);
```

`kLeftoverStructure` lists what the pass drops today: `backup_info`, `buddy_roles`, `dive_profiles`, `tank_pressure_profiles`, `diver_settings.default_ceiling_source`, and each checklist column the v297 to v300 and v336 backstops drop. Read those backstops for the exact names.

- [ ] **Step 1: Write the failing tests**

`expected_structure_test.dart`, on a fresh in-memory `AppDatabase`:

```dart
test('a fresh database has no differences', () async {
  expect(await findStructureDifferences(db), isEmpty);
});
test('the raw lists name everything drift does not declare', () async {
  final live = await readStructure(db);
  expect(live.indexes, kRawIndexes, reason: 'Update kRawIndexes');
  expect(live.triggers, kRawTriggers, reason: 'Update kRawTriggers');
  final declared = {for (final t in db.allTables) t.actualTableName};
  expect(live.tables.keys.toSet().difference(declared), kRawTables.keys.toSet());
});
```

`structure_check_test.dart`, on hand-built `DatabaseStructure` values, one test per case: a missing table, a missing column, a changed type, a changed NOT NULL, a missing index, a missing trigger, a present leftover table and a present leftover column each give exactly one `StructureDifference` with the right problem and name; an unknown extra table, column and index give none. Then for one column in each of five declared tables, `ALTER TABLE ... DROP COLUMN` on the real database reports exactly that column.

- [ ] **Step 2: Run both files; expect a compile failure.** `flutter test test/core/database/open_check/expected_structure_test.dart test/core/database/open_check/structure_check_test.dart`
- [ ] **Step 3: Implement.** Column types come from `column.type.sqlTypeName(...)`, upper-cased on both sides. `readStructure` runs two queries: tables and columns joined through `pragma_table_info`, then indexes and triggers from `sqlite_master`, skipping `sqlite_%` and `kChangeLogTriggerPrefix`. Fill the raw lists from the test's failure output, sorted.
- [ ] **Step 4: Run both files; expect PASS.**
- [ ] **Step 5: Commit** `feat(database): compare a database's structure with what the code expects`

### Task 2: The stamp and the owed mark

**Files:**
- Create: `lib/core/database/tables/open_check_tables.dart`, `lib/core/database/migrations/helpers/open_check_migrations.dart`, `lib/core/database/open_check/open_check_store.dart`
- Modify: `lib/core/database/database.dart` (table list, version, rung comment), `migrations/app_database_migrations.dart` (part), `migrations/ladder/rungs_v454_onward.dart`, `migrations/before_open_table_backstops.dart`, `change_log/change_log_policy.dart` (excluded), `lib/features/agent_access/data/sql/sql_denied_set.dart`, `tool/demo_data/src/checks/coverage_check.dart`
- Test: `test/core/database/open_check/open_check_store_test.dart`, `test/core/database/migration_v463_open_check_test.dart`

**Interfaces:**
- Consumes: `expectedStructure`.
- Produces:

```dart
class OpenCheck extends Table {            // 'open_check', one row, id = 1, never synced
  IntColumn get id; TextColumn get stamp /* nullable */; IntColumn get checkedAt /* nullable */;
  BoolColumn get repairsOwed /* default false */;
}

const int kFullPassRevision = 1; // raise when a routine changes and the structure does not
String openStampFor(AppDatabase db, {String buildDate = buildDateDefine});

abstract final class OpenCheckStore {
  static Future<({String? stamp, bool repairsOwed})> read(DatabaseConnectionUser db);
  static Future<void> saveStamp(DatabaseConnectionUser db, String stamp);
  static Future<void> clearStamp(DatabaseConnectionUser db);
  static Future<void> setRepairsOwed(DatabaseConnectionUser db, bool owed);
}
```

- [ ] **Step 1: Write the failing tests.** Store: an empty table reads `(stamp: null, repairsOwed: false)`; stamp and mark survive a reopen and do not overwrite each other; `openStampFor` is stable for one build and differs when `buildDate` differs. Migration: a version 462 file gains the table; a file stamped 463 without it gains it from the backstop.
- [ ] **Step 2: Run them; expect a compile failure.**
- [ ] **Step 3: Implement**, following `held_media` (v401) for every place a local-only table is registered. The stamp is a SHA-256 over the schema version, build date, `kFullPassRevision` and the expected structure in sorted order. Run `dart run build_runner build --delete-conflicting-outputs`.
- [ ] **Step 4: Run the tests from Tasks 1 and 2; expect PASS.**
- [ ] **Step 5: Commit** `feat(database): remember when a database was last fully checked (v463)`

### Task 3: Launch decides

**Files:**
- Create: `lib/core/database/migrations/before_open_decision.dart`, `test/helpers/statement_counter.dart`
- Modify: `before_open.dart` (`_beforeOpen` renamed `_runFullPass`, body unchanged), `database.dart` (`AppDatabase(super.e, {this.onMigrationProgress, this.headless = false})`, `bool ranFullPass = false`), `lib/core/services/database_service.dart` (pass `headless: !allowSchemaUpgrade`)
- Test: `test/core/database/open_check/launch_decision_test.dart`

**Interfaces:**
- Consumes: Tasks 1 and 2.
- Produces: `Future<void> AppDatabase.runFullPass()` for the repair service; `ranFullPass`; `StatementCounter` (a `QueryInterceptor` that also wraps the executor drift hands to `beforeOpen`).

- [ ] **Step 1: Write the failing tests** on temp files, each reopening a database that has been opened once:

```dart
test('a healthy, stamped database skips the pass', () async {
  final counter = await reopen(path);
  expect(db.ranFullPass, isFalse);
  expect(counter.statements, lessThan(120)); // was 1,063
});
```

The pass runs, and the open after it skips, for: a dropped index; a dropped column; a cleared stamp; another build's stamp; `repairsOwed` (then cleared); a leftover `backup_info`. Also: deleted built-in dive types, roles, service kinds, currency rules, site types and templates come back without the pass; `PRAGMA foreign_keys` is 1 after both kinds of open; change log triggers exist after both; a check that throws runs the pass; a headless open with an old stamp and `repairsOwed` skips, and leaves both as they were; a headless open with a missing column heals it and saves no stamp.

Healing sample, one drop each, all present after one reopen: `dives.weather_code`, `dive_tanks.transmitter_serial`, `diver_settings.trend_gap_collapse_months`, `trips.parent_trip_id`, `buddies.name_suffix`, tables `saved_queries` and `site_features`, index `idx_dives_diver_datetime`.

Review Focus 1: three existing upgrade fixtures (one below v100, one near v183, one near v340) upgrade, then `findStructureDifferences` is empty and the next open skips.

- [ ] **Step 2: Run; expect the skip tests to FAIL.**
- [ ] **Step 3: Implement `_beforeOpen(OpeningDetails details)`.** Order: decide with foreign keys still off; if needed, `_runFullPass()`, then compare again and either save the stamp and clear the mark, or log the differences and save nothing; if not needed, `PRAGMA foreign_keys = ON`, `_seedBuiltInLists()`, `_assertChangeLog()`. `_seedBuiltInLists` runs the existing `kSeedBuiltIn...Sql` constants, `_seedBuiltInPreDiveTemplates()` and the built-in service kind categories, each guarded on its table.
- [ ] **Step 4: If an upgrade fixture reports a permanent difference,** fix the expectation when the code reads both shapes alike, or the rung's backstop when it does not. Record which in the commit.
- [ ] **Step 5: Run this file, then the existing test files that reopen a file database and expect a data repair** (find them with `grep -rl "NativeDatabase(File\|NativeDatabase(file" test/core/database`), by path. Where one fails only because the pass was skipped, clear the stamp before its reopen.
- [ ] **Step 6: Commit** `perf(database): run the full open pass only when the database needs it`

### Task 4: One function for the data repairs

**Files:**
- Create: `lib/core/database/data_repairs.dart`
- Modify: the five repairs that return `void` so they return `int`: `_backfillMissingDataSources`, `_backfillDiveComputerIds`, `backfillImportedDiveComputers`, `backfillTankSharedComputers`, `_backfillProfileSeriesHistoryRows`; `before_open.dart` (collect their counts)
- Test: `test/core/database/data_repairs_test.dart`

**Interfaces:**
- Produces:

```dart
class DataRepairCounts {
  const DataRepairCounts({this.dives = 0, this.computers = 0, this.internal = 0});
  final int dives;     // sources, computer links, shared cylinders, course links, owner links
  final int computers; // serials, computers registered, connections, gear items
  final int internal;  // profile history rows and settings values: never shown
  DataRepairCounts operator +(DataRepairCounts other);
}
Future<DataRepairCounts> runDataRepairs(AppDatabase db);
Future<DataRepairCounts> AppDatabase.runFullPass(); // now returns what it repaired
```

- [ ] **Step 1: Classify.** For each row-touching step in `before_open*.dart`, decide by the spec's rule whether its rows can arrive after the upgrade, and write the table (step, decision, reason) into the doc comment of `runDataRepairs`. Already decided: in are shared cylinders, profile history, legacy owner fold, course links, missing sources, dive computer links, serials, imported computers, connections, device gear and `gas_consumption_display` values; out are steps that write only when they have just added a column.
- [ ] **Step 2: Write the failing tests.** One per repair marked in: insert the row shape it fixes into an open, stamped database, call `runDataRepairs(db)`, assert the row is fixed and the right count is 1; a second call returns all zeros. One failing repair does not stop the rest.
- [ ] **Step 3: Implement** in the order `_runFullPass` uses, each in its own try with a `developer.log`, and `notifyUpdates` for the tables that changed.
- [ ] **Step 4: Run; expect PASS. Commit** `refactor(database): one function runs the data repairs and counts them`

### Task 5: Repairs run when the rows arrive

**Files:**
- Create: `lib/core/services/database_repair/repair_debt.dart`
- Modify: `import_wizard_providers.dart` (around `performImport`), `dive_import_service.dart` (`importDives`), `sync_service.dart` (before each apply, where device gear is healed today, and the end of `_adoptReplacedLibraryRun`), and the comments that promise "the next open" in `uddf_entity_importer.dart`, `dive_computer_repository_impl.dart`, `orphaned_source_relinker.dart`, `dive_computer_item_redirect.dart`
- Test: `test/core/services/database_repair/repair_debt_test.dart`, plus one case in the import wizard, download and sync test files that cover those methods

**Interfaces:**
- Consumes: `runDataRepairs`, `OpenCheckStore`.
- Produces:

```dart
class RepairDebt {
  static Future<RepairDebt> begin(AppDatabase db); // sets the mark
  Future<void> settle();   // runs the repairs; clears the mark if they all succeed
                           // and no other debt on this database is open. Never throws.
  void abandon();          // closes this debt and leaves the mark
  static Future<T> guard<T>(AppDatabase? db, Future<T> Function() body); // begin, body, settle in finally
}
```

- [ ] **Step 1: Write the failing tests.** `guard` marks before the body runs and clears after; a body that throws still settles and rethrows (Review Focus 3); a failing repair leaves the mark; two overlapping guards clear only when the second ends; a closed database makes `settle` return without throwing, and a different open database keeps its own mark (Review Focus 4); a null database just runs the body. In the three callers: an arriving dive with samples and no source has its source row when the call returns, with the database never reopened.
- [ ] **Step 2: Run; expect FAIL. Step 3: Implement.** Sync calls `begin` once per run, before its first apply, and only when there is something to apply.
- [ ] **Step 4: Run the new file and the three changed files by path; expect PASS. Commit** `feat(sync): repair arriving rows straight away instead of at the next launch`

### Task 6: Share the after-sync repairs, and respect a cleared temperature

**Files:**
- Create: `lib/core/services/database_repair/peer_row_repairs.dart`
- Modify: `sync_service.dart` (`_repairLegacyPeerRows` calls it), `lib/core/database/dive_water_temp_fill.dart`
- Test: `test/core/services/database_repair/peer_row_repairs_test.dart`, the existing water temperature fill test file

**Interfaces:**
- Produces: `Future<PeerRowRepairResult> runPeerRowRepairs(AppDatabase db, SyncRepository sync, {Iterable<String>? diveIds, Iterable<String>? switchDiveIds, Future<int> Function()? clearTankLabels})`, where `PeerRowRepairResult` has `int corrected` and `List<Object> failures`.

- [ ] **Step 1: Write the failing tests.** Fill: a dive whose `hand_set_fields` contains `waterTemp` stays empty; unmarked, unreadable and null `hand_set_fields` still fill. Shared function: with `diveIds: null` it corrects one example each of a combined summary, a start time, a source duration and a last service date, and returns 4; without `clearTankLabels` a cylinder named like a transmitter label keeps its name; one failing repair is listed and the rest still run.
- [ ] **Step 2: Run; expect FAIL. Step 3: Implement,** keeping sync's order and its table updates. The fill reads the marks in SQL, testing `json_valid` first.
- [ ] **Step 4: Run both files and the existing sync repair test files that name `_repairLegacyPeerRows`, by path; expect PASS.**
- [ ] **Step 5: Commit** twice: `fix(sync): keep a water temperature the diver cleared` and `refactor(sync): share the after-sync repairs`

### Task 7: The repair itself

**Files:**
- Create: `lib/core/services/database_repair/database_repair_service.dart`
- Modify: `change_log_scope.dart` (`ChangeLogLabels.databaseRepair = 'database_repair'`), `lib/features/change_log/presentation/change_log_labels.dart`
- Test: `test/core/services/database_repair/database_repair_service_test.dart`

**Interfaces:**
- Consumes: Tasks 1 to 6.
- Produces:

```dart
enum RepairStep { file, backup, structure, diveDetails, computers }
enum RepairStepState { waiting, running, done, failed, skipped }

class RepairStepResult { final RepairStep step; final RepairStepState state; final int corrected; }
class RepairReport {
  final Map<RepairStep, RepairStepResult> steps;
  bool get foundNothing; // every step done, nothing corrected
}

class DatabaseRepairService {
  DatabaseRepairService({required AppDatabase db, required SyncRepository sync, required Future<void> Function() backup});
  Future<RepairReport> run({void Function(RepairReport progress)? onProgress});
}
```

- [ ] **Step 1: Write the failing tests** on a file database:
  - A corrupted page: `file` fails, everything else is skipped, `backup` was never called.
  - `backup` throws: it fails, the later steps are skipped, no row changed.
  - A dropped index, a wrong combined summary and an unlinked computer give 1 each in `structure`, `diveDetails` and `computers`; a second run has `foundNothing`.
  - A step that throws is failed and the later steps run; `PRAGMA foreign_keys` is 1 afterwards.
  - The change log has one operation, source `system`, label `database_repair`, and reverting it restores the combined summary.
  - A dive its computer's item was taken off stays without it; a chosen cylinder name stays; a cleared water temperature stays empty.
  - Review Focus 2: with a repair that throws `StateError` in place of a kill, the owed mark is set and the next open runs the pass.
  - Review Focus 5: a second connection holding `BEGIN IMMEDIATE` past the busy timeout fails that step only.
- [ ] **Step 2: Run; expect FAIL.**
- [ ] **Step 3: Implement.** File and backup run outside; the rest inside `db.exclusively`, with `RepairDebt.begin` first. The change log scope opens inside the exclusive block and is skipped as an entry when nothing was corrected. Structure: differences, foreign keys off, `runFullPass()`, foreign keys on in `finally`, differences again; `corrected` is before minus after, and any left over fail the step. `computers` adds the pass's counts to a further `runDataRepairs`. The pass's `dives` count goes to `diveDetails`. Finish with `notifyUpdates` for every table and a saved stamp when all steps are done.
- [ ] **Step 4: Run; expect PASS. Commit** `feat(database): a repair that checks, backs up, fixes and reports`

### Task 8: The page

**Files:**
- Create: `repair_database_providers.dart`, `repair_database_page.dart`
- Modify: `data_tools_page.dart`, `lib/core/router/app_router.dart` (`/settings/repair-database`), every ARB file, `docs/user/settings.md` (the Data tools list)
- Test: `test/features/settings/presentation/pages/repair_database_page_test.dart`, `data_tools_page_test.dart`

**Interfaces:**
- Consumes: `DatabaseRepairService`, `isSyncingProvider`, `demoModeActiveProvider`, `backupServiceProvider`.
- Produces: `repairDatabaseProvider`, holding `RepairReport?` and whether a run is going.

- [ ] **Step 1: Take the before screenshot** of Data tools, phone and desktop, with the `run` skill, before any UI code changes.
- [ ] **Step 2: Write the failing widget tests.** The row opens the page and is disabled in demo mode. The page shows the spec's text and button. During a sync the button is disabled and the reason shows. While running, back does nothing and the current step shows progress. A report with counts shows one line each; `foundNothing` shows "No problems found."; a damaged file shows a button to `/settings/backup`; a failed backup says nothing was changed; the "other devices" line shows only when sync is on. No overflow at 320 and 1400 wide with text scale 2.
- [ ] **Step 3: Run; expect FAIL. Step 4: Implement,** then translate every new key and run `flutter gen-l10n`.
- [ ] **Step 5: Run both files; expect PASS. Commit** `feat(settings): Repair database page`

### Task 9: Prove it

- [ ] **Step 1: Time the open again** on copies of the same library at 42 and about 15,000 dives, three opens each, before and after. Put both in the PR. Delete the copies.
- [ ] **Step 2: Run the app** on a copy with a dropped index and a wrong combined summary. Press the button; check the page, the backup and the change log entry. Do the same in a browser build, where `exclusively` crosses a worker.
- [ ] **Step 3: After screenshots:** Data tools and the page (before a run, problems found, no problems, a failure), phone and desktop, light and dark.
- [ ] **Step 4: Check** `dart format .`, `flutter analyze`, and every test file written or changed in this plan, by path.
- [ ] **Step 5: Update the comments** that say a repair runs "on every open" where that is no longer true, and commit.
