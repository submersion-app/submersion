# Pre-dive Checklist Run Safety Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make a pre-dive checklist run harder to get wrong: a recorded pause re-check on strict-order runs, a forced decision on out-of-range readings, a Hide done toggle, and a bounded screen hold.

**Architecture:** One schema step adds two nullable times to run steps and one synced diver setting. The re-check rule is a pure function in `ChecklistSessionEngine`, fed by the stored times, so the run screen holds no "already asked" state. The run screen becomes a stateful widget that evaluates the rule on open, on resume and before each action, and its dialogs move to their own files.

**Tech Stack:** Flutter, Riverpod (`ConsumerStatefulWidget`, `StateNotifier`), Drift, `package:clock`, `shared_preferences`, `wakelock_plus` through `ScreenAwake`.

**Spec:** `docs/design/specs/2026-12-23-checklist-run-safety-design.md`. Read it first; this plan argues from it.

## Global Constraints

- Schema version: written against main at **465**, with open pull requests claiming up to **470**. First numbered 471, it was renumbered to **480**, used throughout, when main reached 477. Task 2 Step 1 re-checks; if 480 is taken, use the next free number everywhere, including the test file name.
- `minimumCompatibleSchemaVersion` stays **442**. Do not raise it.
- Column DDL must match the Drift declaration exactly: `INTEGER` for the two nullable times, `INTEGER NOT NULL DEFAULT 10` for the setting.
- Files under `lib/core/database/tables/` and `lib/core/database/migrations/` must stay at or under 800 lines. `tables/diver_settings_tables.dart` is at 792: the new column may add at most 3 lines.
- Never put migration code or tables in `database.dart` beyond the version constant and the `migrationVersions` entry.
- Every new string goes in all 12 ARB files (`lib/l10n/arb/app_*.arb`: en, ar, de, es, fr, he, hu, it, ja, nl, pt, zh) with a real translation, then `flutter gen-l10n`, and the generated `app_localizations*.dart` files are committed.
- No English text is written into run data. Markings are derived from stored values.
- Colours, type, spacing and radii come from the APIs in `docs/developer/ui-conventions.md`, never from literals. Read it before Task 6.
- No em-dashes or en-dash punctuation in any file. No tool or model attribution in commits or the pull request.
- Run only the test files this plan names, by path, wrapped as `timeout 900 flutter test <path>`. Never a folder, never the whole suite, never the architecture guards by hand; the pre-push hook and CI run those.
- `dart run build_runner build --delete-conflicting-outputs` is always run unfiltered. Its success line is "Built with build_runner".
- Run `dart format .` before every commit.
- Agent access must not be able to write either re-check time.

## Review Focus

Conditions the spec implies that are easy to miss. Each is pinned by a test in the task named.

1. **Resume and a tap arrive together.** Only one re-check dialog may be on screen. Task 6, test "a second trigger while the dialog is open shows nothing new".
2. **The run is completed or aborted on another device while the dialog is open.** Answering must not throw at the diver. Task 6, test "an answer on a run that became locked is dropped quietly".
3. **A run with no Done step yet** (nothing ticked, or only skipped and flagged steps). No re-check. Task 3, test "no candidate, never due".
4. **A template with a minimum above its maximum.** The out-of-range message must still read sensibly. Task 7, test "inverted limits use the between form".
5. **The run screen closes while the screen hold is held or its timer is pending.** No hold may leak. Task 9, test "closing the page releases the hold".

## File Structure

Created:

| File | Responsibility |
| --- | --- |
| `lib/features/pre_dive/domain/checklist_recheck_pause.dart` | The pause-length choices and tolerant parsing |
| `lib/features/pre_dive/presentation/helpers/checklist_recheck_pause_label.dart` | Translated label for a pause choice |
| `lib/features/pre_dive/presentation/providers/pre_dive_hide_done_provider.dart` | Device preference for Hide done |
| `lib/features/pre_dive/presentation/widgets/recheck_dialog.dart` | The pause re-check dialog |
| `lib/features/pre_dive/presentation/widgets/value_entry_dialog.dart` | Reading entry, moved out of the run screen |
| `lib/features/pre_dive/presentation/widgets/out_of_range_dialog.dart` | Fix it or Keep and flag, and its message |
| `lib/features/pre_dive/presentation/widgets/session_section_header.dart` | Section title with its resolved count |
| `lib/features/settings/presentation/widgets/checklist_recheck_tile.dart` | The Settings > Manage control |

Modified, by task: see each task's **Files** block.

## Before Starting

- [x] An issue exists for this work: #6075. Use it in code comments and the pull request.
- [ ] The worktree is initialised: `git submodule update --init --recursive`, `flutter pub get`, `dart run build_runner build --delete-conflicting-outputs`.
- [ ] The branch contains current `origin/main`.

---

### Task 1: Pause-length choices

**Files:**
- Create: `lib/features/pre_dive/domain/checklist_recheck_pause.dart`
- Test: `test/features/pre_dive/domain/checklist_recheck_pause_test.dart`

**Interfaces:**
- Produces:
  ```dart
  enum ChecklistRecheckPause {
    off(0), min5(5), min10(10), min15(15), min30(30);
    const ChecklistRecheckPause(this.minutes);
    final int minutes;
    static const defaultValue = ChecklistRecheckPause.min10;
    static ChecklistRecheckPause fromMinutes(int? minutes);
    Duration? get duration; // null for off
  }
  ```

- [ ] **Step 1: Write the failing test**

```dart
test('stored minutes map to their choice', () {
  expect(ChecklistRecheckPause.fromMinutes(0), ChecklistRecheckPause.off);
  expect(ChecklistRecheckPause.fromMinutes(15), ChecklistRecheckPause.min15);
});
test('anything else reads as the default', () {
  for (final stored in [null, -1, 7, 999]) {
    expect(ChecklistRecheckPause.fromMinutes(stored), ChecklistRecheckPause.min10);
  }
});
test('off has no duration, the rest are minutes', () {
  expect(ChecklistRecheckPause.off.duration, isNull);
  expect(ChecklistRecheckPause.min30.duration, const Duration(minutes: 30));
});
```

- [ ] **Step 2: Run** `timeout 900 flutter test test/features/pre_dive/domain/checklist_recheck_pause_test.dart`. Expected: FAIL, the library does not exist.
- [ ] **Step 3: Implement the enum**, following `lib/features/insights/domain/trend_gap_threshold.dart`.
- [ ] **Step 4: Run the same command.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(pre-dive): pause-length choices for the checklist re-check`.

---

### Task 2: Schema step for the three columns

**Files:**
- Modify: `lib/core/database/tables/pre_dive_tables.dart` (class `PreDiveSessionItems`, after `completedAt`)
- Modify: `lib/core/database/tables/diver_settings_tables.dart` (before `createdAt`)
- Modify: `lib/core/database/database.dart` (`currentSchemaVersion`, `migrationVersions`)
- Modify: `lib/core/database/migrations/ladder/rungs_v454_onward.dart`
- Modify: `lib/core/database/migrations/helpers/pre_dive_migrations.dart`
- Modify: `lib/core/database/migrations/before_open_child_columns.dart`
- Modify: `lib/core/database/migrations/before_open_settings_columns.dart`
- Modify: `lib/core/services/sync/sync_data_serializer.dart` (`_applyDiverSettingDefaults`, beside `'trendGapCollapseMonths': 12`)
- Modify: `lib/features/settings/presentation/conflicts/catalogue/people_planning_fields.dart`
- Modify: `lib/features/settings/presentation/conflicts/catalogue/diver_settings_fields.dart`
- Modify: `lib/features/settings/presentation/conflicts/conflict_enum_labels_settings.dart`
- Create: `lib/features/pre_dive/presentation/helpers/checklist_recheck_pause_label.dart`
- Modify: all 12 ARB files, and the generated l10n files
- Regenerate: `sql_column_notes.generated.dart` with `dart run tool/generate_sql_column_notes.dart`
- Test: `test/core/database/migration_v480_checklist_recheck_test.dart`

**Interfaces:**
- Consumes: `ChecklistRecheckPause` (Task 1).
- Produces:
  - Drift columns `PreDiveSessionItems.reconfirmedAt`, `PreDiveSessionItems.recheckFailedAt` (`IntColumn`, nullable, epoch ms) and `DiverSettings.checklistRecheckMinutes` (`IntColumn`, default 10).
  - Helpers `_assertSessionItemRecheckColumns()` and `_assertChecklistRecheckMinutesColumn()`.
  - `String checklistRecheckPauseLabel(ChecklistRecheckPause pause, AppLocalizations l10n)`.
  - `checklistRecheckPauseLabeler` (a `ConflictEnumLabeler`).
  - Strings: `settings_checklistRecheck_off` ("Off"), `settings_checklistRecheck_minutes` (plural on `count`: "{count} minutes"), `settings_conflict_field_reconfirmedAt` ("Re-confirmed"), `settings_conflict_field_recheckFailedAt` ("Found not done at re-check"), `settings_conflict_field_checklistRecheckMinutes` ("Re-check after a pause").

- [ ] **Step 1: Confirm the version number.** Run `git fetch origin main` and read `currentSchemaVersion` on `origin/main`; run `gh pr list --state open --limit 100 --json number,title,files` and check which open pull requests touching `lib/core/database/` claim versions above it. Use the next free number in place of 480 everywhere below.

- [ ] **Step 2: Write the failing migration test**, using `test/core/database/migration_v458_dive_detail_order_customised_test.dart` as the harness template and `migration_v187_session_item_overdue_services_test.dart` for the session-item table shape. Tests and their assertions:

```dart
test('v480 is in the ladder', () {
  expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(480));
  expect(AppDatabase.migrationVersions, contains(480));
});
test('the columns are additive and did not move the sync floor', () {
  expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(480));
});
test('upgrade from 479 adds all three columns', () async {
  // pre_dive_session_items row seeded before the upgrade:
  expect(row['reconfirmed_at'], isNull);
  expect(row['recheck_failed_at'], isNull);
  // diver_settings row seeded before the upgrade:
  expect(settings['checklist_recheck_minutes'], 10);
});
test('beforeOpen heals a database already at v480 that lacks them', ...);
test('the asserts are idempotent at v479 and v480', ...);
test('a database with no pre_dive_session_items table is left alone', ...);
```

- [ ] **Step 3: Run** `timeout 900 flutter test test/core/database/migration_v480_checklist_recheck_test.dart`. Expected: FAIL on "v480 is in the ladder".

- [ ] **Step 4: Declare the columns.** In `PreDiveSessionItems`, after `completedAt`:

```dart
  /// The latest "Yes, it's done" at a pause re-check (issue #6075). Trusted
  /// only while the item is done and this is not older than completedAt;
  /// cleared on reset and on a fresh resolve.
  IntColumn get reconfirmedAt => integer().nullable()();

  /// The latest "No, take me back" at a pause re-check. History: written by
  /// that answer and never cleared.
  IntColumn get recheckFailedAt => integer().nullable()();
```

In `DiverSettings`, exactly three lines so the file stays under its limit:

```dart
  // v480: checklist pause re-check, minutes; 0 is off (issue #6075).
  IntColumn get checklistRecheckMinutes =>
      integer().withDefault(const Constant(10))();
```

- [ ] **Step 5: Add the helpers** to `PreDiveMigrations` in `helpers/pre_dive_migrations.dart`, using `_addColumnIfMissing` (see `helpers/dive_detail_order_migrations.dart`): `_assertSessionItemRecheckColumns()` adds `reconfirmed_at INTEGER` and `recheck_failed_at INTEGER` to `pre_dive_session_items`; `_assertChecklistRecheckMinutesColumn()` adds `checklist_recheck_minutes INTEGER NOT NULL DEFAULT 10` to `diver_settings`.

- [ ] **Step 6: Wire the step.** Append to `rungs_v454_onward.dart`, with a comment in the house style naming the issue and why the number was chosen:

```dart
    if (from < 480) await _assertSessionItemRecheckColumns();
    if (from < 480) await _assertChecklistRecheckMinutesColumn();
    if (from < 480) await reportProgress();
```

Add `await _assertSessionItemRecheckColumns();` to `_assertChildRowColumns` in `before_open_child_columns.dart` and `await _assertChecklistRecheckMinutesColumn();` to the settings backstop in `before_open_settings_columns.dart`, each with a one-line "v480 backstop" comment. Set `currentSchemaVersion = 480` and append `480` with its comment to `migrationVersions`. Do not touch `before_open.dart`.

- [ ] **Step 7: Sync default.** Add `'checklistRecheckMinutes': 10,` to the map in `_applyDiverSettingDefaults`.

- [ ] **Step 8: Strings and label helper.** Add the five strings to all 12 ARB files with translations. Implement `checklistRecheckPauseLabel`: `off` returns `settings_checklistRecheck_off`, every other choice returns `settings_checklistRecheck_minutes(pause.minutes)`. Run `flutter gen-l10n`.

- [ ] **Step 9: Conflict catalogue.** In `people_planning_fields.dart` add `'reconfirmedAt'` and `'recheckFailedAt'` as `FieldKind.dateTime` entries, like `'startedAt'`. In `conflict_enum_labels_settings.dart` add `checklistRecheckPauseLabeler`, built like `trendGapThresholdLabeler` with `storedAs: (v) => '${v.minutes}'`. In `diver_settings_fields.dart` add `'checklistRecheckMinutes'` as `FieldKind.enumValue` with that labeler.

- [ ] **Step 10: Generate.** Run `dart run build_runner build --delete-conflicting-outputs` in the background and wait for it to exit; then `dart run tool/generate_sql_column_notes.dart`.

- [ ] **Step 11: Run the migration test.** Expected: PASS.

- [ ] **Step 12: Commit** `feat(database): columns for recorded checklist re-checks (v480)`.

---

### Task 3: Run-step fields and the re-check rule

**Files:**
- Modify: `lib/features/pre_dive/domain/entities/pre_dive_session.dart` (`PreDiveSessionItem`)
- Modify: `lib/features/pre_dive/domain/services/checklist_session_engine.dart`
- Test: `test/features/pre_dive/domain/entities/pre_dive_entities_test.dart`
- Test: `test/features/pre_dive/domain/services/checklist_session_engine_test.dart`

**Interfaces:**
- Produces on `PreDiveSessionItem`:
  ```dart
  final DateTime? reconfirmedAt;
  final DateTime? recheckFailedAt;
  /// reconfirmedAt when state is done, completedAt is set and
  /// reconfirmedAt is not before it; otherwise null.
  DateTime? get validReconfirmedAt;
  /// validReconfirmedAt minus completedAt, or null.
  Duration? get reconfirmedAfter;
  ```
  Both fields join the constructor, `copyWith` (with the `_undefined` sentinel, as `completedAt` does) and `props`.
- Produces on `ChecklistSessionEngine`:
  ```dart
  /// The resolved item with the latest completedAt, or null when there is
  /// none or when that item is not done. Equal times: the later in the list.
  static PreDiveSessionItem? recheckCandidate(List<PreDiveSessionItem> items);

  /// Latest of the candidate's completedAt, its validReconfirmedAt, and the
  /// latest recheckFailedAt on any item. Null when there is no candidate.
  static DateTime? recheckReference(List<PreDiveSessionItem> items);

  /// True only when the session is in progress and strict order, pause is
  /// not null, there is a candidate, and now minus the reference is greater
  /// than pause.
  static bool isRecheckDue({
    required PreDiveSession session,
    required List<PreDiveSessionItem> items,
    required Duration? pause,
    required DateTime now,
  });
  ```

- [ ] **Step 1: Write the failing entity tests**

```dart
final t0 = DateTime(2026, 12, 13, 7, 35);
test('a re-confirmation at or after the tick is valid', () {
  final i = item(state: PreDiveItemState.done, completedAt: t0,
      reconfirmedAt: t0.add(const Duration(minutes: 14)));
  expect(i.validReconfirmedAt, t0.add(const Duration(minutes: 14)));
  expect(i.reconfirmedAfter, const Duration(minutes: 14));
});
test('a re-confirmation older than the tick is ignored', () {
  final i = item(state: PreDiveItemState.done, completedAt: t0,
      reconfirmedAt: t0.subtract(const Duration(minutes: 1)));
  expect(i.validReconfirmedAt, isNull);
  expect(i.reconfirmedAfter, isNull);
});
test('a pending or flagged item has no valid re-confirmation', () {
  for (final s in [PreDiveItemState.pending, PreDiveItemState.flagged]) {
    expect(item(state: s, completedAt: t0, reconfirmedAt: t0).validReconfirmedAt, isNull);
  }
});
test('copyWith can clear both times and props include them', () { ... });
```

- [ ] **Step 2: Write the failing engine tests.** Pause is 10 minutes unless stated; `done(n, at)` is a done item ticked at `at`.

```dart
test('due once the pause has passed since the last tick', () {
  final items = [done(0, t0), pending(1)];
  expect(due(items, now: t0.add(const Duration(minutes: 10))), isFalse); // not greater
  expect(due(items, now: t0.add(const Duration(minutes: 11))), isTrue);
});
test('never due on a free-order run, a locked run, or with the pause off', () {
  final items = [done(0, t0), pending(1)];
  final late = t0.add(const Duration(hours: 2));
  expect(due(items, now: late, strict: false), isFalse);
  expect(due(items, now: late, status: PreDiveSessionStatus.completed), isFalse);
  expect(due(items, now: late, pause: null), isFalse);
});
test('no candidate, never due', () {
  final late = t0.add(const Duration(hours: 2));
  expect(due([pending(0), pending(1)], now: late), isFalse);
  expect(due([skipped(0, t0), pending(1)], now: late), isFalse);
  expect(due([done(0, t0), flagged(1, t0.add(const Duration(minutes: 1)))], now: late), isFalse);
});
test('a valid re-confirmation restarts the pause', () {
  final items = [done(0, t0, reconfirmedAt: t0.add(const Duration(minutes: 30))), pending(1)];
  expect(due(items, now: t0.add(const Duration(minutes: 35))), isFalse);
  expect(due(items, now: t0.add(const Duration(minutes: 41))), isTrue);
});
test('a stale re-confirmation does not restart it', () {
  final items = [done(0, t0, reconfirmedAt: t0.subtract(const Duration(hours: 1))), pending(1)];
  expect(due(items, now: t0.add(const Duration(minutes: 11))), isTrue);
});
test('a No on one step does not make the step before it due', () {
  final no = t0.add(const Duration(minutes: 20));
  final items = [done(0, t0), pending(1, recheckFailedAt: no), pending(2)];
  expect(ChecklistSessionEngine.recheckCandidate(items)!.id, 'i0');
  expect(due(items, now: no.add(const Duration(minutes: 1))), isFalse);
  expect(due(items, now: no.add(const Duration(minutes: 11))), isTrue);
});
test('a clock that moved back is never due', () {
  expect(due([done(0, t0), pending(1)], now: t0.subtract(const Duration(hours: 3))), isFalse);
});
test('equal tick times pick the later item in the list', () {
  expect(ChecklistSessionEngine.recheckCandidate([done(0, t0), done(1, t0)])!.id, 'i1');
});
```

- [ ] **Step 3: Run both test files.** Expected: FAIL, the members do not exist.
- [ ] **Step 4: Implement the fields, getters and the three engine functions.**
- [ ] **Step 5: Run both test files.** Expected: PASS.
- [ ] **Step 6: Commit** `feat(pre-dive): the pause re-check rule`.

---

### Task 4: Repository writes

**Files:**
- Modify: `lib/features/pre_dive/data/repositories/pre_dive_session_repository.dart` (`updateItemState`, `_mapItem`, two new methods)
- Modify: `test/architecture/agent_write_coverage_exempt.dart`
- Test: `test/features/pre_dive/data/repositories/pre_dive_session_repository_test.dart`

**Interfaces:**
- Consumes: the Drift columns (Task 2), the entity fields (Task 3).
- Produces:
  ```dart
  /// Stores now as the item's re-confirmed time. Writes only when the item
  /// is done; otherwise does nothing. Throws StateError on a locked session.
  Future<void> recordReconfirmed({required String sessionId, required String itemId});

  /// Stores now as the item's found-not-done time and returns it to pending
  /// (completedAt, overdueServices, sourceValueNumber and reconfirmedAt
  /// cleared, as a reset does). Throws StateError on a locked session.
  Future<void> recordRecheckFailed({required String sessionId, required String itemId});
  ```
- Changed behaviour of `updateItemState`, signature unchanged. It reads the stored row first. A call is **note-only** when the new state is not pending, equals the stored state, and both `valueNumber` and `valueText` are null. Then:

  | Column | To pending | Note-only | Any other call |
  | --- | --- | --- | --- |
  | `completedAt` | null | untouched | now |
  | `overdueServices` | null | untouched | as passed |
  | `reconfirmedAt` | null | untouched | null |
  | `recheckFailedAt` | untouched | untouched | untouched |
  | `sourceValueNumber` | null | untouched | as passed, kept when null |

  Every other column behaves as today. The `sourceValueNumber` row matters
  for agent access, whose note-only write passes the source step's current
  reading and today overwrites the frozen one.

- [ ] **Step 1: Write the failing tests**, in a new group `'re-check (#6075)'`, using the file's existing setup:

```dart
test('a note-only write keeps the tick time', () async {
  // tick item, read completedAt as t1, wait 5 ms, write the same state with only a note
  expect(after.completedAt, t1);
  expect(after.note, 'checked twice');
});
test('a note-only write that passes no snapshot keeps the frozen service list', () async {
  // resolve with one OverdueServiceEntry, then write the same state with only a note
  expect(after.overdueServices, hasLength(1));
});
test('a new reading on the same state stamps a new tick time', () async {
  expect(after.completedAt!.isAfter(t1), isTrue);
});
test('recordReconfirmed stores a time no older than the tick', () async {
  expect(after.validReconfirmedAt, isNotNull);
  expect(after.completedAt, t1); // the tick time did not move
});
test('recordReconfirmed does nothing to an item that is not done', () async {
  expect(pendingAfter.reconfirmedAt, isNull);
});
test('reset and a fresh resolve both clear the re-confirmed time', () async { ... });
test('recordRecheckFailed records the time and resets the item', () async {
  expect(after.state, domain.PreDiveItemState.pending);
  expect(after.completedAt, isNull);
  expect(after.reconfirmedAt, isNull);
  expect(after.recheckFailedAt, isNotNull);
  expect(after.valueNumber, 11.2); // a reset keeps the number, as today
});
test('a later tick and re-confirmation keep the found-not-done time', () async {
  expect(after.recheckFailedAt, failedAt);
});
test('a locked session rejects both re-check writes', () async {
  await expectLater(repository.recordReconfirmed(sessionId: s, itemId: i), throwsStateError);
  await expectLater(repository.recordRecheckFailed(sessionId: s, itemId: i), throwsStateError);
});
test('both re-check writes mark the item pending for sync', () async { ... });
```

- [ ] **Step 2: Run** `timeout 900 flutter test test/features/pre_dive/data/repositories/pre_dive_session_repository_test.dart`. Expected: the new group FAILS.
- [ ] **Step 3: Implement.** Map both columns in `_mapItem` the way `completedAt` is mapped. Both new methods follow `updateItemState`'s shape: `_assertMutable`, one `update ... write`, `markRecordPending` for `_itemEntity`, `SyncEventBus.notifyLocalChange()`, the same logging and rethrow. `recordReconfirmed` adds `state = 'done'` to its `where`.
- [ ] **Step 4: Exempt the new writes from agent access.** In `agent_write_coverage_exempt.dart` add both `pre_dive_session_repository.dart:recordReconfirmed` and `...:recordRecheckFailed` with the reason `'a re-check answer is the diver\'s own act at the unit; an agent never answers for them'`.
- [ ] **Step 5: Run the repository test file.** Expected: PASS, including the existing tests "updateItemState stamps and clears completedAt" and "a note edit leaves the frozen reading alone".
- [ ] **Step 6: Commit** `feat(pre-dive): record re-check answers and stop note edits moving the tick time`.

---

### Task 5: The synced setting and its control

**Files:**
- Modify: `lib/features/settings/presentation/providers/settings_providers.dart` (`AppSettings` field, constructor default, `copyWith`, setter, select provider; follow `trendGapThreshold` at each of its five sites)
- Modify: `lib/features/settings/data/repositories/diver_settings_repository.dart` (the three sites that name `trendGapCollapseMonths`)
- Create: `lib/features/settings/presentation/widgets/checklist_recheck_tile.dart`
- Modify: `lib/features/settings/presentation/pages/manage_section_content.dart` (Checklists group)
- Modify: `docs/user/settings.md` (Checklists table near line 242)
- Modify: 12 ARB files
- Modify: `test/features/settings/presentation/providers/every_setter_waits_for_load_test.dart` (`_changeEverySetting`)
- Modify: the full `SettingsNotifier` fakes that stop compiling: `test/helpers/mock_providers.dart`, and the fakes in `records_page_test.dart`, `settings_page_test.dart`, `settings_page_shared_data_test.dart`
- Test: `test/features/settings/presentation/providers/checklist_recheck_setting_test.dart`
- Test: `test/features/settings/presentation/widgets/checklist_recheck_tile_test.dart`
- Test: `test/core/services/sync/sync_diver_settings_checklist_recheck_test.dart`

**Interfaces:**
- Consumes: `ChecklistRecheckPause`, `checklistRecheckPauseLabel`, the `checklistRecheckMinutes` column.
- Produces:
  - `AppSettings.checklistRecheckPause` (default `ChecklistRecheckPause.min10`).
  - `Future<void> SettingsNotifier.setChecklistRecheckPause(ChecklistRecheckPause value)`.
  - `final checklistRecheckPauseProvider = Provider<ChecklistRecheckPause>(...)`, a `select` on `settingsProvider`.
  - `class ChecklistRecheckTile extends ConsumerWidget`, key `ValueKey('settings_manage_checklistRecheck')`.
  - Strings: `settings_manage_checklistRecheck` ("Re-check after a pause"), `settings_manage_checklistRecheck_subtitle` ("For checklists run in strict order").

- [ ] **Step 1: Write the failing tests.**

Setting round trip (model on the existing trend-gap notifier and repository tests; find them with `grep -rl setTrendGapThreshold test`):

```dart
test('the default is 10 minutes', () => expect(const AppSettings().checklistRecheckPause, ChecklistRecheckPause.min10));
test('the setter stores the choice and it survives a reload', () async {
  await notifier.setChecklistRecheckPause(ChecklistRecheckPause.off);
  expect(stored.checklistRecheckPause, ChecklistRecheckPause.off);
});
test('an unreadable stored number reads as 10 minutes', () async { /* write 7 with raw SQL */ });
```

Old-peer sync (model on `test/core/services/sync/sync_diver_settings_trend_gap_test.dart`):

```dart
test('a settings row from a peer that predates the column reads 10', ...);
test('a peer row without the key keeps the local choice', ...);
```

Tile:

```dart
testWidgets('shows the current choice and writes a new one', (tester) async {
  expect(find.text('Re-check after a pause'), findsOneWidget);
  expect(find.text('10 minutes'), findsOneWidget);
  // open the dropdown, pick Off; the test's notifier fake records the call
  expect(recordedPause, ChecklistRecheckPause.off);
});
```

- [ ] **Step 2: Run the three new test files.** Expected: FAIL.
- [ ] **Step 3: Implement the setting** at the five `settings_providers.dart` sites and the three repository sites. Storage is `checklistRecheckPause.minutes`; reads go through `ChecklistRecheckPause.fromMinutes`.
- [ ] **Step 4: Implement the tile.** A `ListTile` with leading `Icons.timer_outlined`, the title and subtitle strings, and a trailing `DropdownButton<ChecklistRecheckPause>` over all five choices labelled by `checklistRecheckPauseLabel`, as the trend-gap control in `appearance_settings_tiles.dart` does. Add `const ChecklistRecheckTile()` after the two navigation tiles in the Checklists group.
- [ ] **Step 5: Update the setter-coverage list and the fakes** with `setChecklistRecheckPause(ChecklistRecheckPause.min30)` (a non-default value).
- [ ] **Step 6: Add the two strings** to all 12 ARB files, run `flutter gen-l10n`, and add a row to the Checklists table in `docs/user/settings.md`: the setting's name, what it does, and its default of 10 minutes.
- [ ] **Step 7: Run the three new test files and `every_setter_waits_for_load_test.dart`.** Expected: PASS.
- [ ] **Step 8: Commit** `feat(settings): pause length for the checklist re-check`.

---

### Task 6: The pause re-check on the run screen

**Files:**
- Modify: `lib/features/pre_dive/presentation/pages/pre_dive_session_runner_page.dart`
- Create: `lib/features/pre_dive/presentation/widgets/recheck_dialog.dart`
- Modify: `lib/features/pre_dive/presentation/widgets/session_item_tile.dart` (subtitle lines)
- Modify: 12 ARB files
- Test: `test/features/pre_dive/presentation/pages/pre_dive_session_runner_page_test.dart`
- Test: `test/features/pre_dive/presentation/widgets/session_item_tile_test.dart`

**Interfaces:**
- Consumes: `ChecklistSessionEngine.isRecheckDue`, `recheckCandidate`, `recheckReference`; `recordReconfirmed`, `recordRecheckFailed`; `checklistRecheckPauseProvider`; `formatElapsed` from `lib/core/utils/elapsed_duration_format.dart`; `clock.now()` from `package:clock`.
- Produces:
  ```dart
  /// True for "Yes, it's done", false for "No, take me back". Never null:
  /// the dialog cannot be dismissed.
  Future<bool> showRecheckDialog(
    BuildContext context, {
    required PreDiveSessionItem step,
    required Duration elapsed,
  });
  ```
  - `PreDiveSessionRunnerPage` becomes a `ConsumerStatefulWidget` with the same constructor. Its state gains `Future<bool> _passRecheck()`: returns true when no re-check is due; otherwise shows the dialog, applies the answer, and returns false.
  - Strings: `preDive_recheck_title` ("You were gone for a while"), `preDive_recheck_body` ("Your last tick was {elapsed} ago, on:"), `preDive_recheck_question` ("Did you complete this step?"), `preDive_recheck_yes` ("Yes, it's done"), `preDive_recheck_no` ("No, take me back"), `preDive_runner_reconfirmedLine` ("Re-confirmed {time} after a {elapsed} pause"), `preDive_runner_recheckFailedLine` ("Found not done at re-check, {time}").

**Behaviour to build:**
- `_passRecheck` is awaited at the start of every step action (`onDone`, `onEditValue`, `onSkip`, `onFlag`) and of `_complete`. When it returns false the action stops.
- It is also called once after the first frame in which session, items and sections have all loaded, and from an `AppLifecycleListener.onResume`.
- A `_recheckOpen` flag makes a second call return false immediately while a dialog is up.
- The dialog's `step` is `recheckCandidate(items)` and its `elapsed` is `now` minus that step's `completedAt` (the time since the tick, not since a later re-confirmation).
- "Yes" calls `recordReconfirmed`. "No" calls `recordRecheckFailed`, then scrolls the step into view (`Scrollable.ensureVisible` on a `GlobalKey` held per step id).
- A `StateError` from either write (the run became locked elsewhere) is caught and dropped; the screen then redraws as locked from its providers.
- `now` always comes from `clock.now()`.
- The dialog wraps its content in `PopScope(canPop: false)` and is shown with `barrierDismissible: false`. "Yes, it's done" is the filled button.
- In `SessionItemTile`, after the completion-time line: when `item.validReconfirmedAt != null`, a `bodySmall` line `preDive_runner_reconfirmedLine(units.formatTime(validReconfirmedAt), formatElapsed(l10n, item.reconfirmedAfter!))`; when `item.recheckFailedAt != null`, a `bodySmall` line in `colorScheme.error` with `preDive_runner_recheckFailedLine(units.formatTime(recheckFailedAt))`. Both show on pending, resolved and locked rows alike.

- [ ] **Step 1: Extend the test fake.** In `_FakeSessionRepo`, record `recordReconfirmed` and `recordRecheckFailed` calls in lists `reconfirmed` and `failed`, and add a `throwOnRecheck` switch that makes both throw `StateError`. Extend the file's pump helper with an override for `checklistRecheckPauseProvider` and run the widget under `withClock(Clock.fixed(now), ...)`.

- [ ] **Step 2: Write the failing run-screen tests.** `ticked(n, minutesAgo)` is a done item whose `completedAt` is that long before the fixed clock.

```dart
testWidgets('opening a strict run after the pause asks about the last tick', (tester) async {
  await pump(tester, items: [ticked(0, 14), item(1)]);
  expect(find.text('You were gone for a while'), findsOneWidget);
  expect(find.text('Item 0'), findsWidgets);
  expect(find.textContaining('14 min'), findsOneWidget);
});
testWidgets('Yes records the re-confirmation', (tester) async {
  await tester.tap(find.text("Yes, it's done"));
  expect(repo.reconfirmed, ['i0']);
  expect(repo.failed, isEmpty);
});
testWidgets('No records the catch and sends nothing else', (tester) async {
  await tester.tap(find.text('No, take me back'));
  expect(repo.failed, ['i0']);
  expect(repo.calls, isEmpty);
});
testWidgets('a tap after the pause is held back by the dialog', (tester) async {
  // items ticked 2 minutes ago, then advance the clock 20 minutes and tap Item 1
  expect(find.text('You were gone for a while'), findsOneWidget);
  expect(repo.calls, isEmpty); // Item 1 was not ticked
});
testWidgets('resuming the app after the pause asks', (tester) async {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  ...
});
testWidgets('a second trigger while the dialog is open shows nothing new', (tester) async {
  expect(find.text('You were gone for a while'), findsOneWidget);
});
testWidgets('an answer on a run that became locked is dropped quietly', (tester) async {
  repo.throwOnRecheck = true;
  await tester.tap(find.text("Yes, it's done"));
  expect(tester.takeException(), isNull);
});
testWidgets('no dialog on a free-order run, with the pause off, or within the pause', ...);
testWidgets('the dialog cannot be dismissed by the barrier or the back button', ...);
testWidgets('a pause of 26 hours is worded in days and hours', (tester) async {
  await pump(tester, items: [ticked(0, 26 * 60), item(1)]);
  expect(find.textContaining('1d 2h'), findsOneWidget);
});
```

- [ ] **Step 3: Write the failing tile tests.**

```dart
testWidgets('a re-confirmed step shows when and after how long', ...);   // 'Re-confirmed' and '14 min'
testWidgets('a stale re-confirmation shows nothing', ...);
testWidgets('a caught step keeps its found-not-done line after it is ticked again', ...);
```

- [ ] **Step 4: Run both test files.** Expected: the new tests FAIL.
- [ ] **Step 5: Add the seven strings** to all 12 ARB files and run `flutter gen-l10n`.
- [ ] **Step 6: Implement** `recheck_dialog.dart`, convert the page, and add the tile lines, as described under "Behaviour to build".
- [ ] **Step 7: Run both test files.** Expected: PASS, with every pre-existing test in them still passing.
- [ ] **Step 8: Commit** `feat(pre-dive): re-check the last step after a pause on strict-order runs`.

---

### Task 7: Out-of-range readings and blank required readings

**Files:**
- Create: `lib/features/pre_dive/presentation/widgets/value_entry_dialog.dart` (move `_ValueEntryDialog` and its state out of the run screen, renamed `ValueEntryDialog`)
- Create: `lib/features/pre_dive/presentation/widgets/out_of_range_dialog.dart`
- Modify: `lib/features/pre_dive/presentation/pages/pre_dive_session_runner_page.dart` (`_editValue`)
- Modify: 12 ARB files
- Test: `test/features/pre_dive/presentation/widgets/out_of_range_dialog_test.dart`
- Test: `test/features/pre_dive/presentation/pages/pre_dive_session_runner_page_test.dart`

**Interfaces:**
- Produces:
  ```dart
  class ValueEntryDialog extends StatefulWidget {
    const ValueEntryDialog({
      super.key,
      required this.item,
      this.sourceValue,
      this.initialText, // overrides the item's stored reading when not null
      this.initialNote, // overrides the item's stored note when not null
    });
  }
  // pops ({double? value, String? note}), as today

  /// The sentence for a reading outside its range. [probe] is the item with
  /// the typed reading applied.
  String outOfRangeMessage(AppLocalizations l10n, PreDiveSessionItem probe);

  /// True for "Keep and flag"; false for "Fix it" or a dismissal.
  Future<bool> showOutOfRangeDialog(BuildContext context, {required PreDiveSessionItem probe});
  ```
  - Strings: `preDive_outOfRange_title` ("Outside the expected range"), `preDive_outOfRange_between` ("{label}: you entered {value}. Expected {min} to {max}."), `preDive_outOfRange_atLeast` ("{label}: you entered {value}. Expected at least {min}."), `preDive_outOfRange_atMost` ("{label}: you entered {value}. Expected at most {max}."), `preDive_outOfRange_linearityLabel` ("Linearity"), `preDive_outOfRange_fix` ("Fix it"), `preDive_outOfRange_keep` ("Keep and flag"), `preDive_runner_valueRequired` ("Enter a reading").

**Behaviour to build:**
- `outOfRangeMessage`: for a `value` item, `label` is `valueLabel ?? title`, and `value`, `min`, `max` are `formatDecimalForDisplay(n)` followed by a space and `valueUnit` when there is one. For a `cellLinearity` item, `label` is `preDive_outOfRange_linearityLabel` and the three figures are whole percentages with a `%` sign. Both limits present gives the between form, including when the minimum is above the maximum; only a minimum gives at least; only a maximum gives at most.
- `ValueEntryDialog`: when `item.isRequired` and the field is blank, validation fails with `preDive_runner_valueRequired` and the dialog stays open. An optional item still saves blank.
- `_editValue` loops: show the entry dialog; on cancel, stop. Build `probe = item.copyWith(valueNumber: typed, sourceValueNumber: sourceValue)`. If `!probe.valueOutOfRange`, resolve as done, as today. Otherwise show the out-of-range dialog: "Keep and flag" resolves the step as `PreDiveItemState.flagged` with the reading, the typed note and the frozen source value; "Fix it" re-opens the entry dialog with the typed text and note carried in `initialText` and `initialNote`.
- No note text is generated.

- [ ] **Step 1: Write the failing message tests.**

```dart
test('both limits use the between form', () {
  expect(outOfRangeMessage(l10n, value(38, min: 50, max: 62, unit: 'mV', label: 'Cell 3 mV in O2')),
      'Cell 3 mV in O2: you entered 38 mV. Expected 50 mV to 62 mV.');
});
test('a minimum alone uses at least', () {
  expect(outOfRangeMessage(l10n, value(7.1, min: 7.6, unit: 'V', label: 'Ext 9V')),
      'Ext 9V: you entered 7.1 V. Expected at least 7.6 V.');
});
test('a maximum alone uses at most', ...);
test('no unit leaves bare numbers', ...);
test('a linearity item reports the percentage against its floor', () {
  // air 10.0 mV, O2 43.5 mV, floor 95: linearity is 91%
  expect(outOfRangeMessage(l10n, linearity(air: 10.0, o2: 43.5, min: 95)),
      'Linearity: you entered 91%. Expected at least 95%.');
});
test('inverted limits use the between form', () {
  expect(outOfRangeMessage(l10n, value(5, min: 62, max: 50, unit: 'mV', label: 'Cell 1')),
      'Cell 1: you entered 5 mV. Expected 62 mV to 50 mV.');
});
```

- [ ] **Step 2: Write the failing run-screen tests.**

```dart
testWidgets('an in-range reading saves as done with no second dialog', ...);
testWidgets('an out-of-range reading asks before anything is written', (tester) async {
  // enter 38 on a 50 to 62 item, tap OK
  expect(find.text('Outside the expected range'), findsOneWidget);
  expect(repo.calls, isEmpty);
});
testWidgets('Keep and flag saves the reading on a flagged step', (tester) async {
  expect(repo.calls.single.state, PreDiveItemState.flagged);
  expect(repo.calls.single.valueNumber, 38);
  expect(repo.calls.single.note, 'sluggish'); // the typed note, nothing generated
});
testWidgets('Fix it returns to the entry with the typed text and note kept', (tester) async {
  expect(find.widgetWithText(TextFormField, '38'), findsOneWidget);
  expect(repo.calls, isEmpty);
});
testWidgets('a low linearity result asks too', ...);
testWidgets('a required reading cannot be saved blank', (tester) async {
  expect(find.text('Enter a reading'), findsOneWidget);
  expect(repo.calls, isEmpty);
});
testWidgets('an optional reading still saves blank', ...);
```

- [ ] **Step 3: Run both test files.** Expected: the new tests FAIL.
- [ ] **Step 4: Add the eight strings** to all 12 ARB files and run `flutter gen-l10n`.
- [ ] **Step 5: Move the entry dialog, then implement** the validation, `outOfRangeMessage`, `showOutOfRangeDialog` and the `_editValue` loop.
- [ ] **Step 6: Run both test files.** Expected: PASS.
- [ ] **Step 7: Commit** `feat(pre-dive): make an out-of-range reading a decision and refuse a blank required one`.

---

### Task 8: Hide done and section counts

**Files:**
- Create: `lib/features/pre_dive/presentation/providers/pre_dive_hide_done_provider.dart`
- Create: `lib/features/pre_dive/presentation/widgets/session_section_header.dart`
- Modify: `lib/features/pre_dive/presentation/pages/pre_dive_session_runner_page.dart` (progress row and list body)
- Modify: 12 ARB files
- Test: `test/features/pre_dive/presentation/providers/pre_dive_hide_done_provider_test.dart`
- Test: `test/features/pre_dive/presentation/pages/pre_dive_session_runner_page_test.dart`

**Interfaces:**
- Produces:
  ```dart
  class PreDiveHideDoneNotifier extends StateNotifier<bool> {
    Future<void> set(bool hide);
  }
  final preDiveHideDoneProvider =
      StateNotifierProvider<PreDiveHideDoneNotifier, bool>(...);
  // SharedPreferences key 'pre_dive_hide_done', default false.

  class SessionSectionHeader extends StatelessWidget {
    const SessionSectionHeader({
      super.key,
      required this.title,
      required this.resolved,
      required this.total,
    });
  }
  ```
  - Strings: `preDive_runner_hideDone` ("Hide done"), `preDive_runner_sectionCount` ("{resolved} / {total}"), `preDive_runner_allResolved` ("All steps are resolved.").

**Behaviour to build:**
- The provider follows `csv_unit_mode_provider.dart`.
- The progress row gains a `FilterChip` labelled `preDive_runner_hideDone`, shown only while the run is in progress. The row is a `Wrap`, so at a narrow width or large text the chip moves under the bar instead of overflowing.
- `SessionSectionHeader` shows the title (one line, ellipsis) and, right-aligned, the count; when `resolved == total` it also shows a check icon and uses `onSurfaceVariant` for the title. It is used for every section whether the toggle is on or off.
- With the toggle on, in an in-progress run: resolved steps (done, skipped, flagged) are not built; a section's header still shows. When no step is visible, one `preDive_runner_allResolved` line shows above the Complete button.
- A locked run ignores the stored preference and shows everything.
- Hiding never changes which list is passed to the engine: `displayOrdered` keeps every step.

- [ ] **Step 1: Write the failing tests.**

```dart
test('hide done starts off and remembers a change', () async { ... });

testWidgets('every section header shows its resolved count', (tester) async {
  expect(find.text('2 / 2'), findsOneWidget);
  expect(find.text('1 / 3'), findsOneWidget);
});
testWidgets('with Hide done on, resolved steps are not built but headers stay', (tester) async {
  await tester.tap(find.text('Hide done'));
  await tester.pumpAndSettle();
  expect(find.text('Item 0'), findsNothing); // done
  expect(find.text('Item 3'), findsOneWidget); // pending
  expect(find.text('Assembly'), findsOneWidget);
});
testWidgets('flagged and skipped steps hide too, and the flag chip stays', ...);
testWidgets('strict order still picks the same next step with Hide done on', ...);
testWidgets('when every step is resolved the list says so', (tester) async {
  expect(find.text('All steps are resolved.'), findsOneWidget);
});
testWidgets('a run with no sections hides steps without headers', ...);
testWidgets('a locked run shows every step and no toggle', ...);
testWidgets('the progress row does not overflow at 320 wide and 2x text', (tester) async {
  expect(tester.takeException(), isNull);
});
testWidgets('a 41-step run with Hide done on builds only the unresolved steps', ...);
testWidgets('a long section title is cut short and its count stays on the row', (tester) async {
  // 120-character title at 320 wide
  expect(find.text('0 / 2'), findsOneWidget);
  expect(tester.takeException(), isNull);
});
```

- [ ] **Step 2: Run both test files.** Expected: the new tests FAIL.
- [ ] **Step 3: Add the three strings** to all 12 ARB files and run `flutter gen-l10n`.
- [ ] **Step 4: Implement** the provider, the header and the run-screen changes.
- [ ] **Step 5: Run both test files.** Expected: PASS.
- [ ] **Step 6: Commit** `feat(pre-dive): hide finished steps and show a count on each section`.

---

### Task 9: Bounded screen hold

**Files:**
- Modify: `lib/features/pre_dive/presentation/pages/pre_dive_session_runner_page.dart`
- Test: `test/features/pre_dive/presentation/pages/pre_dive_session_runner_page_test.dart`

**Interfaces:**
- Consumes: `ScreenAwake.acquire()` returning `ScreenAwakeHold` with `release()`; `ScreenAwake.debugHolders`, `debugToggle`, `debugReset` for tests; `checklistRecheckPauseProvider`.

**Behaviour to build:**
- The state holds `ScreenAwakeHold? _awake` and `Timer? _awakeLapse`.
- The hold is wanted when the run is in progress and strict order. The bound is the pause length, or 10 minutes when the pause is Off.
- `_touchScreenHold()` takes the hold if it is not held and restarts the lapse timer. It is called when the run first loads as in progress and strict, on every step action, and on a re-check answer.
- When the timer fires, the hold is released. The next step action takes it again.
- The hold is released and the timer cancelled when the run becomes locked, and in `dispose`.

- [ ] **Step 1: Write the failing tests.** In `setUp`, stub `ScreenAwake.debugToggle` to a no-op recorder and register `addTearDown(ScreenAwake.debugReset)`.

```dart
testWidgets('a strict in-progress run holds the screen', (tester) async {
  expect(ScreenAwake.debugHolders, 1);
});
testWidgets('a free-order run and a locked run do not', ...); // debugHolders 0
testWidgets('the hold lapses after the pause with no action and returns on a tap', (tester) async {
  await tester.pump(const Duration(minutes: 10, seconds: 1));
  expect(ScreenAwake.debugHolders, 0);
  await tester.tap(find.text('Item 1'));
  await tester.pump();
  expect(ScreenAwake.debugHolders, 1);
});
testWidgets('with the pause off the hold still lapses after 10 minutes', ...);
testWidgets('closing the page releases the hold', (tester) async {
  await tester.pumpWidget(const SizedBox());
  expect(ScreenAwake.debugHolders, 0);
  await tester.pump(const Duration(minutes: 30)); // no pending timer fires on a dead state
  expect(tester.takeException(), isNull);
});
```

- [ ] **Step 2: Run the test file.** Expected: the new tests FAIL.
- [ ] **Step 3: Implement** as described.
- [ ] **Step 4: Run the test file.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(pre-dive): keep the screen on during a strict-order run, within a bound`.

---

### Task 10: Export, agent document and older peers

**Files:**
- Modify: `lib/core/services/export/excel/pre_dive_excel_export_service.dart` (Items header and row)
- Modify: `lib/features/agent_access/data/documents/logbook_documents.dart` (`preDiveSessionItemDocument`)
- Test: the existing Excel export test (find with `grep -rl "Checklist Items" test`)
- Test: the existing agent document test (find with `grep -rl preDiveSessionItemDocument test`)
- Test: `test/core/services/sync/cross_version_roundtrip_test.dart` (its last group already edits a `preDiveSessionItems` row from an older peer)

**Behaviour to build:**
- Items sheet: add `'Reconfirmed At'` and `'Recheck Failed At'` immediately after `'Completed At'`, with row values `_dateTime(item.validReconfirmedAt, dateFormat)` and `_dateTime(item.recheckFailedAt, dateFormat)` in the same positions.
- Agent document: add `'reconfirmed_at': instant(i.validReconfirmedAt)` and `'recheck_failed_at': instant(i.recheckFailedAt)`. `lib/features/agent_access/data/writes/families/pre_dive_session_writes.dart` is not changed: neither key becomes writable.

- [ ] **Step 1: Write the failing tests.**

```dart
// Excel
test('the items sheet carries both re-check times by header', () {
  expect(cell(row: 1, header: 'Reconfirmed At'), isNotEmpty);
  expect(cell(row: 1, header: 'Recheck Failed At'), isNotEmpty);
  expect(cell(row: 2, header: 'Reconfirmed At'), ''); // a stale time exports blank
  expect(cell(row: 1, header: 'Required'), 'Yes');    // later columns did not shift
});
// Agent document
test('the item document exposes both re-check times', () {
  expect(doc['reconfirmed_at'], isNotNull);
  expect(doc['recheck_failed_at'], isNotNull);
});
// Cross-version
test('an older peer re-publishing an item keeps both local re-check times', ...);
test('after an older peer re-ticks the step, the stale re-confirmation is not trusted', () {
  expect(item.reconfirmedAt, isNotNull);      // still stored
  expect(item.validReconfirmedAt, isNull);    // not trusted
});
```

- [ ] **Step 2: Run the three test files.** Expected: the new tests FAIL (the cross-version ones may already pass, which is the proof the overlay behaves as the spec says; keep them).
- [ ] **Step 3: Implement** the two changes.
- [ ] **Step 4: Run the three test files.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(pre-dive): show re-check times in the export and the agent document`.

---

### Task 11: Check both ends, then open the pull request

**Files:**
- Modify: `docs/design/specs/2026-12-23-checklist-run-safety-design.md` (header only: status, issue number)

- [ ] **Step 1: Walk the spec's "Both ends of the range" list** against the widget tests written above. Each line there must be covered by a named test; add any that is missing to the task that owns the code.
- [ ] **Step 2: Run `dart format .`** and confirm `git status` shows only intended files.
- [ ] **Step 3: Update the spec header** with the issue number and status "Implemented".
- [ ] **Step 4: Commit** `docs(pre-dive): record the run-safety design as implemented`.
- [ ] **Step 5: Push.** The pre-push hook runs format, analyze, the architecture guards and the affected tests. Fix whatever it reports and push again. Do not write to `lib/` or `test/` while a push is running.
- [ ] **Step 6: Open the pull request** against `main`. The description closes or references `#6075` with the keyword directly before the number, and has a Screenshots section, attached through the project's secret gist: the run screen before and after (toggle off and on), the re-check dialog, the out-of-range dialog, a step row with both trace lines, and the settings tile, each at phone and desktop width. If taking screenshots from a development build is not safe on this machine, stop and ask Eric how to capture them.
- [ ] **Step 7: After the pull request opens,** list its unresolved review threads and its merge state before calling it done.
