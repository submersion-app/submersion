# Dive Details Default Card Order Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task (native, in this session). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Photos & Video moves above Details and Equipment below Weights and buoyancy for every diver who never rearranged the Dive Details cards, recorded from now on by a synced "order customised" flag.

**Architecture:** The enum order changes. A new constants file holds the four shipped defaults and the rule that decides whether a saved order is customised. The repository resolves the order when it builds `AppSettings` from a row. A new `diver_settings` boolean column (schema v458) is set by the two drag paths and cleared by Reset. A change-log revert of the list takes the flag with it.

**Tech Stack:** Flutter, Drift (SQLite), Riverpod, flutter_test.

**Spec:** `docs/design/specs/2026-12-19-dive-detail-default-card-order-design.md` (issue #5940)

## Global Constraints

- Schema version 458 (open PRs claim 454 and 455; main is at 457). Column-only rung, no backfill, floor unchanged.
- Column: `diver_settings.dive_detail_order_customised INTEGER NOT NULL DEFAULT 0`; Drift `diveDetailOrderCustomised`, `boolean().withDefault(const Constant(false))`.
- The flag syncs under the row clock (`hlc`). It is not a `SyncFactGroups` member.
- New default order (enum declaration order and `defaultSections`, identical): `profile, decoStatus, tissueLoading, safetyReview, tanks, sacSegments, media, details, environment, altitude, health, surfaceGps, tide, navTrack, weights, equipment, buddies, signatures, sightings, tags, notes, incidents, documents, customFields, diveLab, dataSources`.
- No file over 800 lines. `change_log_revert_service.dart` is at 795, so its change must not add lines. `dive_detail_sections.dart` is at 499.
- No literal colours, no em-dashes anywhere, no AI attribution in commits.
- Run only the test files written or changed, by path. Never a folder.
- `dart format .` and `flutter analyze` before each commit.
- Stage explicit paths. `test/zz_shots/` (the throwaway screenshot test) is never staged.

## Review Focus

1. **A diver whose list was saved by v1.4.x and never re-saved.** Raw JSON with `decoO2`, `reefHealth`, no `surfaceGps` or `profile` must read as untouched and show the new order. Pinned in Task 1 (`raw v1.4.0 list reads untouched`).
2. **Hidden and unfolded cards keep their state across the reorder.** An untouched diver with Media hidden and Notes unfolded keeps both. Pinned in Task 1 (`resolution keeps visibility and fold`).
3. **A drag that changes nothing**, such as dropping a card where it was, must not set the flag. Pinned in Task 4 (`no-op reorder leaves the flag off`).
4. **A section added in a later release** must not turn untouched divers into customised ones. The rule compares only the ids a shipped order names. Pinned in Task 1 (`an id the shipped order lacks does not break the match`).
5. **A settings row synced in from an older peer lacking the column** reads false, and a custom order in it still reads customised. Pinned in Task 3 (`custom order with flag false reads customised`).

---

### Task 1: New default order and the customised rule

**Files:**
- Modify: `lib/core/constants/dive_detail_sections.dart` (enum order, `defaultSections`, and any doc comment naming a neighbour that no longer holds)
- Create: `lib/core/constants/dive_detail_section_defaults.dart`
- Test: `test/core/constants/dive_detail_section_defaults_test.dart`
- Modify: any existing test that hard-codes the old order (find with `grep -rln "signatures, DiveDetailSectionId.equipment\|DiveDetailSectionId.sightings,\s*DiveDetailSectionId.media" test`, plus `test/core/constants/dive_detail_sections_test.dart`)

**Interfaces:**
- Produces, in `dive_detail_section_defaults.dart`:
  - `const List<List<DiveDetailSectionId>> kShippedDiveDetailOrders`: the four historical orders from the spec (0 to 3) and the new default, each as the spec writes it.
  - `bool isShippedDiveDetailOrder(List<DiveDetailSectionConfig> sections, {List<List<DiveDetailSectionId>> orders = kShippedDiveDetailOrders})`: true when, for some order `o` in `orders`, the ids of `sections` filtered to those in `o` equal `o`. The filter is why a section added in a later release, wherever `ensureAllSections` puts it, never makes an untouched order look customised.
  - `({List<DiveDetailSectionConfig> sections, bool customised}) resolveDiveDetailOrder(List<DiveDetailSectionConfig> sections, {required bool flag})`: `customised = flag || !isShippedDiveDetailOrder(sections)`. When customised, it returns `sections` unchanged. Otherwise it returns `defaultSections` order, with each entry's `visible` and `expanded` taken from the same id in `sections`.

- [ ] **Step 1: Write the failing tests** in `dive_detail_section_defaults_test.dart`:
  - `defaultSections follows the new order`: `DiveDetailSectionConfig.defaultSections.map((s) => s.id)` equals the Global Constraints list, `media` sits at `indexOf(details) - 1` and `equipment` at `indexOf(weights) + 1`.
  - `every shipped order names each current id once`: each `kShippedDiveDetailOrders` entry has length `DiveDetailSectionId.values.length` and `toSet()` equals `values.toSet()`.
  - `the current default is a shipped order`: `kShippedDiveDetailOrders` contains `DiveDetailSectionId.values`.
  - `each historical default reads untouched`: for each of orders 0 to 3, `sectionsFromJson(jsonEncode([for (id) {'id': id.name, 'visible': true}]))` makes `resolveDiveDetailOrder(..., flag: false)` return `customised == false` with ids equal to `DiveDetailSectionId.values`.
  - `raw v1.4.0 list reads untouched`: JSON for `decoO2 sacSegments details environment altitude tide weights tanks buddies signatures equipment sightings media tags notes customFields dataSources`. Also the 2026-07-25 raw list `decoO2 safetyReview sacSegments details environment altitude tide reefHealth surfaceGps weights buoyancy tanks buddies signatures equipment sightings media tags notes customFields preDiveChecklist dataSources`. Each, read through `sectionsFromJson`, resolves to `customised == false`.
  - `resolution keeps visibility and fold`: order 3 with `media` `visible: false` and `notes` `expanded: true`. The resolved list has `media` at its new index with `visible == false`, and `notes` with `expanded == true`.
  - `custom order stays`: order 3 with `tags` and `notes` swapped resolves to `customised == true` and the identical list.
  - `flag wins over a shipped order`: order 3 with `flag: true` resolves to `customised == true` and the order unchanged.
  - `an id the shipped order lacks does not break the match`: with `orders: [order 3 without diveLab]`, both order 3 and order 3 with `diveLab` moved to the top return `true`. Order 3 with `tags` and `notes` swapped returns `false`.

- [ ] **Step 2: Run** `flutter test test/core/constants/dive_detail_section_defaults_test.dart`. Expected: FAIL (file and symbols missing).

- [ ] **Step 3: Implement.** Reorder the enum and `defaultSections` to the Global Constraints list. Create `dive_detail_section_defaults.dart` with the three symbols above. Keep the enum's `documents` comment true (it stays after `notes`/`incidents`).

- [ ] **Step 4: Run** the new test file plus `test/core/constants/dive_detail_sections_test.dart` and `test/core/constants/dive_detail_section_pairs_test.dart` (if present). Fix any old-order assertion in those files to the new order. Expected: PASS.

- [ ] **Step 5: Commit** `feat(dive-log): new default dive detail card order and the customised-order rule`.

---

### Task 2: The column, rung, sync default and conflict label

**Files:**
- Modify: `lib/core/database/tables/diver_settings_tables.dart` (column after `diveDetailLayout`, with a v458 doc comment)
- Create: `lib/core/database/migrations/helpers/dive_detail_order_migrations.dart` (`part of '../app_database_migrations.dart'`, extension `DiveDetailOrderMigrations on AppDatabase`, `Future<void> _assertDiveDetailOrderCustomisedColumn()` calling `_addColumnIfMissing('diver_settings', 'dive_detail_order_customised', 'INTEGER NOT NULL DEFAULT 0')`)
- Modify: the `part` list that holds `naming_level_migrations.dart`; `lib/core/database/migrations/ladder/rungs_v454_onward.dart` (`if (from < 458)` assert and `reportProgress`, numbering comment like v457's); `lib/core/database/migrations/before_open_settings_columns.dart` (v458 backstop line); `lib/core/database/database.dart` (`currentSchemaVersion = 458`)
- Modify: `lib/core/services/sync/sync_data_serializer.dart` schema defaults map: `'diveDetailOrderCustomised': false` beside the dive detail entries
- Modify: `lib/features/settings/presentation/conflicts/catalogue/diver_settings_fields.dart`: `'diveDetailOrderCustomised': ConflictField((l) => l.settings_conflict_field_diveDetailOrderCustomised, FieldKind.boolean)`
- Modify: all 11 `lib/l10n/arb/app_*.arb`: `settings_conflict_field_diveDetailOrderCustomised`. The en value is `Dive detail card order customised`, translated in each locale, with an `@` description in `app_en.arb`. Then regenerate the l10n Dart files the way the repo does (`flutter gen-l10n`).
- Regenerate: Drift (`dart run build_runner build --delete-conflicting-outputs`, unfiltered, in the background) and `dart run tool/generate_sql_column_notes.dart`
- Test: `test/core/database/migration_v458_dive_detail_order_customised_test.dart`

**Interfaces:**
- Produces: `DiverSetting.diveDetailOrderCustomised` (bool) and `DiverSettingsCompanion.diveDetailOrderCustomised` (Value<bool>).

- [ ] **Step 1: Write the failing migration test**, modelled on `migration_v456_marine_life_naming_level_test.dart`:
  - `v458 is in the ladder`: `AppDatabase.currentSchemaVersion >= 458`.
  - `upgrade from 457 adds the column reading false`: a 457 database with one `diver_settings` row and no column, opened as `AppDatabase`, reads `dive_detail_order_customised` as `false`.
  - `the assert is idempotent`: a database at 457 that already has the column (value 1) keeps 1 after open.
- [ ] **Step 2: Run** the test. Expected: FAIL.
- [ ] **Step 3: Implement** the table column, helper, rung, backstop, version bump, sync default, conflict field, ARB keys. Then run codegen, gen-l10n and the column-notes generator.
- [ ] **Step 4: Run** the migration test, `test/features/settings/presentation/conflicts/conflict_field_catalogue_coverage_test.dart`, `test/features/settings/presentation/conflicts/conflict_labels_complete_test.dart`, and `test/core/services/sync/sync_diver_settings_fallback_test.dart`. Expected: PASS. Then `flutter analyze`.
- [ ] **Step 5: Commit** `feat(settings): record whether the diver arranged the dive detail cards (schema v458)`, staging the generated files with explicit paths.

---

### Task 3: Carry the flag in AppSettings and resolve the order on read

**Files:**
- Modify: `lib/features/settings/presentation/providers/settings_providers.dart`: `final bool diveDetailOrderCustomised;` beside `diveDetailSections`, constructor default `false`, and `copyWith(bool? diveDetailOrderCustomised)`. `copyWith(clearDiveDetailSections: true)` also sets it false.
- Modify: `lib/features/settings/data/repositories/diver_settings_repository.dart`: write `diveDetailOrderCustomised: Value(s.diveDetailOrderCustomised)` in the create companion and the update companion. Read it in `_mapRowToAppSettings`. In `getSettingsForDiver`, apply the resolution to the result of `_withIncidentsShown`.
- Modify: `lib/features/settings/data/repositories/diver_settings_incidents_shown.dart` only if the resolution helper lives there. Otherwise add a private `AppSettings _withResolvedOrder(AppSettings s)` to the repository, calling `resolveDiveDetailOrder(s.diveDetailSections, flag: s.diveDetailOrderCustomised)` and copying both results back.
- Modify: `test/helpers/mock_providers.dart` if its fake settings need the field
- Test: `test/features/settings/data/repositories/diver_settings_repository_dive_detail_order_test.dart` (model on `diver_settings_repository_show_dive_figure_test.dart`)

**Interfaces:**
- Consumes: `resolveDiveDetailOrder` (Task 1); `DiverSetting.diveDetailOrderCustomised` (Task 2).
- Produces: `AppSettings.diveDetailOrderCustomised` (bool) and `AppSettings.copyWith({bool? diveDetailOrderCustomised})`.

- [ ] **Step 1: Write the failing tests:**
  - `a new diver reads the new default with the flag off`.
  - `an old default row reads the new order`: write the row's `dive_detail_sections` directly as order 3 JSON, with `media` hidden. `getSettingsForDiver` returns ids equal to `DiveDetailSectionId.values`, `media.visible == false`, and the flag `false`.
  - `custom order with flag false reads customised`: the row holds order 3 with two cards swapped and the column 0. The result keeps the saved order and reads the flag `true`.
  - `flag set keeps an old default`: the row holds order 3 and the column 1. The result keeps order 3.
  - `the flag round-trips through update`: `updateSettingsForDiver` with `diveDetailOrderCustomised: true` reads back `true`.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement** as listed under Files.
- [ ] **Step 4: Run** the new test plus `diver_settings_repository_show_dive_figure_test.dart` and `test/features/settings/presentation/providers/settings_notifier_real_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(settings): follow the current dive detail default until the diver arranges the cards`.

---

### Task 4: Set the flag on a drag, clear it on Reset

**Files:**
- Modify: `settings_providers.dart` `SettingsNotifier`: add `Future<void> reorderDiveDetailSections(List<DiveDetailSectionConfig> sections)`. It writes the list and, only when the id order differs from the current one, `diveDetailOrderCustomised: true`, all in one `_update`. `resetDiveDetailSections` clears the flag through the `copyWith` from Task 3.
- Modify: `lib/features/settings/presentation/pages/dive_detail_sections_page.dart` `_onReorder` calls `reorderDiveDetailSections`
- Modify: `lib/features/dive_log/presentation/widgets/dive_detail_properties_menu.dart` `onReorder` calls `reorderDiveDetailSections`
- Modify: test mocks that implement `SettingsNotifier` and back these pages (`test/features/settings/presentation/pages/dive_detail_sections_page_test.dart`, the properties menu's test, and `test/helpers/mock_providers.dart`). Each gains `reorderDiveDetailSections`.
- Test: `test/features/settings/presentation/providers/dive_detail_order_customised_notifier_test.dart`, plus a case in each page test.

**Interfaces:**
- Consumes: `AppSettings.diveDetailOrderCustomised` (Task 3).
- Produces: `SettingsNotifier.reorderDiveDetailSections(List<DiveDetailSectionConfig>)`.

- [ ] **Step 1: Write the failing tests:**
  - Notifier: `reorder sets the flag with the new order in one write` (one repository update carrying both); `no-op reorder leaves the flag off`; `reset clears the flag`; `toggling visibility leaves the flag alone` (via `setDiveDetailSections`); `folding leaves the flag alone` (via `setDiveDetailSectionExpanded`).
  - Settings page: a drag calls `reorderDiveDetailSections` (the mock records it).
  - Properties menu: a reorder calls `reorderDiveDetailSections`; a toggle still calls `setDiveDetailSections`.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the new and changed test files. Expected: PASS.
- [ ] **Step 5: Commit** `feat(settings): a dragged dive detail card marks the order as the diver's own`.

---

### Task 5: Revert the flag with the order

**Files:**
- Modify: `lib/core/database/change_log/change_log_policy.dart`: add `Set<String> changeLogColumnsRevertedWith(String table, String column)`. It returns `{column}`, or both `dive_detail_sections` and `dive_detail_order_customised` when `table == 'diver_settings'` and `column` is either of them.
- Modify: `lib/features/change_log/data/services/change_log_revert_service.dart`: `_planEdits`'s `String? only` becomes `Set<String>? only` (`!only.contains(column)`), and `planField` passes `changeLogColumnsRevertedWith(event.table, column)`. No net added lines.
- Test: the existing revert service test (find with `grep -rln "planField" test/features/change_log`) gains a case; the policy gets `test/core/database/change_log/change_log_columns_reverted_with_test.dart`.

**Interfaces:**
- Consumes: the column name `dive_detail_order_customised` (Task 2).

- [ ] **Step 1: Write the failing tests:**
  - Policy: `the dive detail list and flag revert together` (both directions), and `any other column reverts alone` (`diver_settings`/`dive_detail_layout` returns `{'dive_detail_layout'}`).
  - Service: an entry whose one event changed both columns. `planField(eventId, 'dive_detail_sections')` plans items for both columns.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** both test files. Expected: PASS. Check that `wc -l change_log_revert_service.dart` is at most 800.
- [ ] **Step 5: Commit** `feat(change-log): undoing a dive detail reorder also undoes its customised mark`.

---

### Task 6: After screenshots and wrap-up

- [ ] **Step 1:** Re-run `test/zz_shots/sections_shot_test.dart --update-goldens` (taller surface so Data Sources shows). Copy the PNG to the scratchpad as `01-dive-detail-sections-after.png`, and the before as `01-dive-detail-sections-before.png` (already taken). Then delete `test/zz_shots/`.
- [ ] **Step 2:** `git status` shows no `zz_shots`, `goldens/` or `failures/` paths. `dart format .` and `flutter analyze` are clean.
