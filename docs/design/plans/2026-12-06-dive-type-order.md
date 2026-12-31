# Dive Type Order Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in this session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Each diver gets their own order of dive types, alphabetical until they drag one, used on the Dive types page, in every picker and on the type badges of their dives, with a reset back to alphabetical (issue #5418).

**Architecture:** A nullable JSON id list in `diver_settings.dive_type_order` (null means alphabetical) rides the existing settings load, save, sync and conflict plumbing. Pure functions in `lib/features/dive_types/domain/dive_type_order.dart` do the ordering; `diveTypesProvider` applies it, so pickers and exports inherit it, and a rank map lets badge rows sort a dive's type ids once per list.

**Tech Stack:** Flutter, Riverpod, Drift (SQLite), ARB localization.

**Spec:** `docs/design/specs/2026-12-06-dive-type-order-design.md`

## Global Constraints

- Schema version **420**, not the spec's 418: open PRs claim 418 (#5403, #5417, #5428) and 419 (#5423). The ladder allows gaps. Task 2 corrects the spec line.
- New tables and rungs never go in `database.dart` beyond `currentSchemaVersion` and the `migrationVersions` entry; the rung goes in `migrations/ladder/rungs_v340_onward.dart`, the helper in `migrations/helpers/`.
- Alphabetical means `foldedTextComparator` from `lib/core/text/text_sort.dart` over `DiveTypeDisplay.localizedName(l10n)`, tie-broken by id.
- A dive's stored type order (`dive_dive_types.created_at`, first row = representative type) is never rewritten by this feature; only display sorts.
- Every user-visible string goes through the ARB files in all 12 locales, inserted beside a neighbouring key of the same group.
- No em-dashes anywhere. Run only the test files this plan writes or changes, by path.

## Review Focus

1. **A non-English diver.** Alphabetical follows the translated names, so a German diver sees the German names in order, not the English order with German labels. Task 1 and Task 3 test with `l10nForLocaleTag('de')`.
2. **Accented custom names.** A custom type "Épave" sorts among the E's, not after "Wreck". Task 1 tests it.
3. **A type created after the diver reordered** lands at the end, not alphabetically among the ordered ones. Task 1 (pure) and Task 3 (provider) test it.
4. **Saving a dive after reordering** keeps the dive's representative type: the multi-select field's `onChanged` hands back the stored order, not the displayed one. Task 5 tests it.
5. **Dragging while a built-in is hidden** writes the hidden type into the order too, so showing it again puts it back where it was. Task 4 tests it.

---

### Task 1: Ordering functions

**Files:**
- Create: `lib/features/dive_types/domain/dive_type_order.dart`
- Test: `test/features/dive_types/domain/dive_type_order_test.dart`

**Interfaces:**
- Produces:
  - `List<T> orderDiveTypes<T>(List<T> types, List<String>? order, {required String Function(T) idOf, required String Function(T) nameOf})`: null or empty `order` gives alphabetical (`foldedTextComparator(nameOf, tieBreak: idOf)`); otherwise the types whose id is in `order`, in that order, then the rest alphabetically. Unknown ids in `order` are skipped; a duplicated id counts at its first position. Returns a new list.
  - `List<String> movedDiveTypeOrder(List<String> displayedIds, int oldIndex, int newIndex)`: `removeAt(oldIndex)` then `insert(newIndex, id)` (the indices `onReorderItem` reports), a new unmodifiable list.
  - `Map<String, int> diveTypeRanks(List<String> orderedIds)`: id to position.
  - `List<String> sortedByDiveTypeRank(Iterable<String> ids, Map<String, int> ranks)`: stable sort by rank; ids missing from `ranks` keep their relative order after the ranked ones. Returns `ids` as a list unchanged in order when `ranks` is empty.

- [ ] **Step 1: Write the failing tests**

Use a record `(String id, String name)` as `T`. Tests:
- `null order is alphabetical by displayed name`: `[('wreck','Wreck'), ('boat','Boat'), ('kelp','Kelp forest')]` gives ids `['boat','kelp','wreck']`.
- `alphabetical folds case and accents`: names `'Wreck'`, `'épave'`, `'Boat'` give `['Boat','épave','Wreck']` by name.
- `ties break by id`: two entries named `'Night'` with ids `'b'` and `'a'` give `['a','b']`.
- `stored order wins, the rest follow alphabetically`: order `['wreck','boat']` over wreck, boat, cave, altitude gives `['wreck','boat','altitude','cave']`.
- `unknown and duplicate ids are ignored`: order `['gone','wreck','wreck','boat']` gives `['wreck','boat', ...rest alphabetical]`.
- `empty order is alphabetical`.
- `German names sort as displayed`: with `l10nForLocaleTag('de')` and `nameOf` = `builtInDiveTypeName(l10n, id)`, the result equals the names sorted by `compareTextForSort` (assert against that computed list, not a literal, so a translation change does not break it), and differs from the English order.
- `movedDiveTypeOrder` moves index 0 to 2 in `['a','b','c']` giving `['b','c','a']`, and 2 to 0 giving `['c','a','b']`.
- `sortedByDiveTypeRank` with ranks `{'b':0,'a':1}` sorts `['a','x','b']` to `['b','a','x']`; with empty ranks returns `['a','x','b']`.

- [ ] **Step 2: Run to verify it fails**

Run: `flutter test test/features/dive_types/domain/dive_type_order_test.dart`
Expected: FAIL, the library does not exist.

- [ ] **Step 3: Implement the four functions** in `dive_type_order.dart`, no Flutter imports, with doc comments citing issue #5418.

- [ ] **Step 4: Run to verify it passes**

Run: `flutter test test/features/dive_types/domain/dive_type_order_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add lib/features/dive_types/domain/dive_type_order.dart test/features/dive_types/domain/dive_type_order_test.dart
git commit -m "feat(dive-types): ordering functions for the diver's dive type order"
```

### Task 2: Storage, settings and sync

**Files:**
- Modify: `lib/core/database/tables/diver_tables.dart` (beside `favouriteDiveTypeIds`, ~584): `TextColumn get diveTypeOrder => text().nullable()();` with a comment (JSON list of dive type ids in the diver's order; null reads as alphabetical; v420, issue #5418).
- Create: `lib/core/database/migrations/helpers/dive_type_order_migrations.dart` (`part of '../app_database_migrations.dart'`, extension `DiveTypeOrderMigrations` with `_assertDiveTypeOrderColumn()` calling `_addColumnIfMissing('diver_settings', 'dive_type_order', 'TEXT')`).
- Modify: `lib/core/database/migrations/app_database_migrations.dart` (the `part` line), `migrations/ladder/rungs_v340_onward.dart` (after v417: `if (from < 420) await _assertDiveTypeOrderColumn(); if (from < 420) await reportProgress();`), `migrations/before_open_settings_columns.dart` (v420 backstop after the last one), `lib/core/database/database.dart` (`currentSchemaVersion = 420`, `420` in `migrationVersions` with a comment: additive nullable column, no backfill, floor does not move, numbered 420 because open work claims 418 and 419).
- Regenerate: `lib/features/agent_access/data/resources/sql_column_notes.generated.dart` via `dart run tool/generate_sql_column_notes.dart`, and Drift code via `dart run build_runner build --delete-conflicting-outputs` (unfiltered, in the background).
- Modify: `lib/features/settings/presentation/providers/settings_providers.dart`: `AppSettings.diveTypeOrder` (`List<String>?`, default null), `copyWith(List<String>? diveTypeOrder, bool clearDiveTypeOrder = false)`, the place that builds settings from defaults (~2630) if it copies lists, and on `SettingsNotifier`: `Future<void> setDiveTypeOrder(List<String> ids)` (stores an unmodifiable copy) and `Future<void> resetDiveTypeOrder()` (clears to null).
- Modify: `lib/features/settings/data/repositories/diver_settings_repository.dart`: write at ~457 and ~884, read at ~1194, using new top-level `@visibleForTesting String? encodeDiveTypeOrder(List<String>? ids)` (null or empty gives null) and `List<String>? decodeDiveTypeOrder(String? raw)` (null, empty, malformed or `[]` gives null; keeps string entries, first occurrence of duplicates).
- Modify: `lib/features/settings/presentation/conflicts/catalogue/diver_settings_fields.dart`: `'diveTypeOrder': ConflictField((l) => l.settings_conflict_field_diveTypeOrder, FieldKind.opaque)`.
- Modify: all 12 `lib/l10n/arb/app_*.arb`: `settings_conflict_field_diveTypeOrder` ("Dive type order") after `settings_conflict_field_favouriteDiveTypeIds`, with an `@` description in `app_en.arb`. Then `flutter gen-l10n`.
- Modify: `test/helpers/mock_providers.dart` (`MockSettingsNotifier` overrides for both setters).
- Modify: `docs/design/specs/2026-12-06-dive-type-order-design.md`: v418 becomes v420, with the reason.
- Test: `test/core/database/migration_v420_dive_type_order_test.dart` (create), `test/features/settings/data/repositories/dive_type_order_codec_test.dart` (create), `test/features/settings/presentation/providers/every_setter_waits_for_load_test.dart` (modify).

**Interfaces:**
- Produces: `AppSettings.diveTypeOrder`, `SettingsNotifier.setDiveTypeOrder(List<String>)`, `SettingsNotifier.resetDiveTypeOrder()`, `l10n.settings_conflict_field_diveTypeOrder`.

- [ ] **Step 1: Write the failing tests**
  - Migration test, modelled on `migration_v403_preferred_currencies_test.dart`: `v420 is in the ladder`; `this rung did not move the sync floor`; `upgrading from v417 adds a null dive_type_order and keeps the row`; for 417 and 420, `a database already carrying the column keeps its order` with `'["wreck","boat"]'`.
  - Codec test: `encodeDiveTypeOrder(null)` and `([])` are null; `(['wreck','boat'])` is `'["wreck","boat"]'`; `decodeDiveTypeOrder` of null, `''`, `'not json'`, `'{}'` and `'[]'` is null; `'["wreck",3,"boat","wreck"]'` gives `['wreck','boat']`; a round trip keeps order.
  - Every-setter test: add `n.setDiveTypeOrder(const ['wreck'])` and `n.resetDiveTypeOrder()` to its lists, following the `setEquipmentDetailSections` entries.

- [ ] **Step 2: Run to verify they fail**

Run: `flutter test test/core/database/migration_v420_dive_type_order_test.dart test/features/settings/data/repositories/dive_type_order_codec_test.dart test/features/settings/presentation/providers/every_setter_waits_for_load_test.dart`
Expected: FAIL (compile errors on the missing names).

- [ ] **Step 3: Implement** the files listed above, then run codegen, `flutter gen-l10n` and the column-notes generator.

- [ ] **Step 4: Run to verify they pass** (same command). Expected: PASS.

- [ ] **Step 5: Commit** with explicit paths (never a folder):

```bash
git add <each file listed above>
git commit -m "feat(dive-types): store each diver's dive type order in their settings"
```

### Task 3: Providers

**Files:**
- Modify: `lib/features/dive_types/presentation/providers/dive_type_providers.dart`
- Modify: `lib/features/dive_log/presentation/formatters/dive_type_label_resolver.dart`
- Test: `test/features/dive_types/presentation/providers/dive_type_order_providers_test.dart` (create; harness from `dive_type_providers_test.dart`)

**Interfaces:**
- Consumes: Task 1 functions; `AppSettings.diveTypeOrder`.
- Produces:
  - `diveTypeOrderProvider`: `Provider<List<String>?>`, selecting a JSON key of `settings.diveTypeOrder` (as `favouriteDiveTypeIdsProvider` does) so it rebuilds only when the order changes.
  - `diveTypesProvider` returns `orderDiveTypes(rows, ref.watch(diveTypeOrderProvider), idOf: id, nameOf: (t) => t.localizedName(l10nForLocaleTag(ref.watch(localeProvider))))`. Update its doc comment.
  - The UDDF export reads `diveTypesProvider` (`export_providers.dart` ~810 and ~1570), so its type definitions follow the order with no change there.
  - `diveTypeRanksProvider`: `Provider<Map<String, int>>` from `diveTypesProvider.value` ids via `diveTypeRanks`; empty while loading.
  - In `dive_type_label_resolver.dart`: `typedef DiveTypeIdOrder = List<String> Function(Iterable<String> ids);` and `DiveTypeIdOrder watchDiveTypeIdOrder(WidgetRef ref)` (call-once-per-list, returning `(ids) => sortedByDiveTypeRank(ids, ranks)`).

- [ ] **Step 1: Write the failing tests** (real test DB, `MockSettingsNotifier`, diver with custom types `kelp` "Kelp forest" and `muck` "Muck"):
  - `with no stored order the provider lists types alphabetically, built-in and custom mixed`: ids equal the localized English names sorted with `compareTextForSort`, and `kelp` sits between built-ins.
  - `a stored order leads, the rest follow alphabetically`: set `['muck','wreck']`; first two ids are `muck`, `wreck`; the rest are alphabetical.
  - `a custom type created after reordering lands at the end`: set an order of every current id, insert `zz-new` "Aardvark"; it is last.
  - `German locale sorts by German names`: override `localeProvider` with `'de'`; ids follow `l10nForLocaleTag('de')` names.
  - `reset returns to alphabetical`: set then `resetDiveTypeOrder()`; alphabetical again.
  - `diveTypeRanksProvider ranks follow the provider order`.

- [ ] **Step 2: Run to verify they fail**

Run: `flutter test test/features/dive_types/presentation/providers/dive_type_order_providers_test.dart`
Expected: FAIL.

- [ ] **Step 3: Implement** the providers and the resolver helper.

- [ ] **Step 4: Run** the new test plus `test/features/dive_types/presentation/providers/dive_type_providers_test.dart` and `dive_types_by_id_provider_test.dart`. Expected: PASS (fix any test that pinned seed order, by asserting the new order).

- [ ] **Step 5: Commit** (explicit paths), `feat(dive-types): list dive types in the diver's order`.

### Task 4: The Dive types page

**Files:**
- Create: `lib/features/dive_types/presentation/widgets/dive_type_tile.dart` (the tile moved out of the page, unchanged content, plus a leading `ReorderableDragStartListener` handle at `index`, as `_EnabledCurrencyTile` does; handle semantics label from ARB).
- Modify: `lib/features/dive_types/presentation/pages/dive_types_page.dart`: one list in the diver's order (`orderDiveTypes` over `diveTypeListNotifierProvider` data with `ref.watch(diveTypeOrderProvider)` and `context.l10n`), `BuiltInShowColumnHeader` above it with a neutral title, a `SliverReorderableList` (`onReorderItem` writes `movedDiveTypeOrder(displayedIds, old, new)` via `setDiveTypeOrder`), the Custom and Built-in section headers removed, and an app-bar reset `IconButton(key: Key('dive-types-reset'), icon: Icons.restart_alt)`, disabled while `diveTypeOrderProvider` is null. Reset calls `resetDiveTypeOrder()` and shows a 5-second snackbar with Undo that restores the previous list through `ProviderScope.containerOf(context, listen: false)`, as `CurrenciesPage._reset` does.
- Modify: all 12 ARB files: `diveTypes_order_reset` ("Reset to alphabetical"), `diveTypes_order_resetDone` ("Dive types sorted alphabetically"), `diveTypes_order_undo` ("Undo"), `diveTypes_order_dragHandle` ("Reorder {name}"), `diveTypes_listHeader` ("Dive types", the header above the Show column) after the `diveTypes_` keys. Retire `diveTypes_customHeader` and `diveTypes_builtInHeader` only if no other file uses them.
- Test: `test/features/dive_types/presentation/pages/dive_types_page_order_test.dart` (create); update `dive_types_page_test.dart`, `dive_types_page_hide_test.dart` and `dive_types_page_favourites_test.dart` where they assert the two sections.

**Interfaces:**
- Consumes: Task 1 `orderDiveTypes`, `movedDiveTypeOrder`; Task 2 setters; Task 3 `diveTypeOrderProvider`.

- [ ] **Step 1: Write the failing tests** (harness from `dive_types_page_favourites_test.dart`):
  - `rows are alphabetical, built-in and custom mixed`: row titles equal the sorted names; `Kelp forest` sits between `Ice` and `Liveaboard`.
  - `dragging a row writes the whole displayed order`: drag `Wreck`'s handle to the top (`tester.drag` on its handle, `pumpAndSettle`); `settings.state.diveTypeOrder!.first == 'wreck'` and its length equals the row count; titles now start with `Wreck`.
  - `dragging while a built-in is hidden keeps it in the order`: hide `night`, drag; `diveTypeOrder` contains `night`.
  - `reset is disabled until the diver reorders`.
  - `reset returns to alphabetical and Undo restores the order`: set an order, tap reset, `diveTypeOrder` is null and rows are alphabetical; tap Undo, the order is back.
  - `custom rows still delete and built-in rows still have a Show switch`.

- [ ] **Step 2: Run to verify they fail.** Run: `flutter test test/features/dive_types/presentation/pages/dive_types_page_order_test.dart`. Expected: FAIL.

- [ ] **Step 3: Implement** the tile, the page and the ARB strings; `flutter gen-l10n`.

- [ ] **Step 4: Run** the four page test files by path. Expected: PASS.

- [ ] **Step 5: Commit** (explicit paths), `feat(dive-types): drag dive types into order and reset to alphabetical`.

### Task 5: A dive's types in the diver's order

**Files:**
- Modify: `lib/features/dive_log/presentation/pages/dive_list_page.dart` (~744) and `lib/features/dive_log/presentation/widgets/compact_dive_list_tile.dart` (~395): new optional parameter `DiveTypeIdOrder? diveTypeIdOrder`; `diveTypeLabels` iterates `diveTypeIdOrder?.call(ids) ?? ids`.
- Modify: every site that passes `diveTypeListVisibilityPredicate:` (7 today: `dive_list_content.dart`, `site_dives_section.dart`, `trip_day_map_page.dart`, `trip_story_day_page.dart`, `global_search_rows.dart` and any others the grep finds) to also pass `diveTypeIdOrder: watchDiveTypeIdOrder(ref)`, built beside the existing resolvers.
- Modify: `lib/features/dive_log/presentation/widgets/dive_hero_header.dart` (~119): sort `visibleHeaderTypeIds` with `watchDiveTypeIdOrder(ref)`.
- Modify: `lib/features/dive_log/presentation/widgets/dive_detail/dive_detail_details_section.dart` (~70) and `dive_detail/editing/dive_header_card_editor.dart` (~194): pass the sorted ids to the label builders.
- Modify: `lib/features/dive_log/presentation/widgets/dive_type_multi_select_field.dart`: chips iterate the sorted ids; `onChanged` and the sheet keep `selectedTypeIds` as given.
- Test: `test/features/dive_log/presentation/widgets/dive_type_display_order_test.dart` (create).

**Interfaces:**
- Consumes: Task 3 `watchDiveTypeIdOrder`, `DiveTypeIdOrder`.

- [ ] **Step 1: Write the failing tests** (order set to `['wreck','night','muck']` reversed against a dive stored as `['muck','night','wreck']`):
  - `CompactDiveListTile badges follow the diver's order` and the same for the card from `dive_list_page.dart`: `DiveTypeBadgeRow.labels` equal `['Wreck','Night','Muck']` in that order.
  - `the hero header badges follow the diver's order`.
  - `the detail Dive type row lists types in the diver's order`.
  - `the multi-select chips follow the diver's order, and a change keeps the stored order`: chips read Wreck, Night, Muck; tap the field, untick nothing, tick `boat`; the value passed to `onChanged` is `['muck','night','wreck','boat']`.
  - `with no badge order threaded in, the stored order is kept` (null `diveTypeIdOrder`).

- [ ] **Step 2: Run to verify they fail.** Run: `flutter test test/features/dive_log/presentation/widgets/dive_type_display_order_test.dart`. Expected: FAIL.

- [ ] **Step 3: Implement.**

- [ ] **Step 4: Run** the new test plus the existing tests of every modified widget (find each by `grep -rl "<WidgetName>(" test`), by path. Expected: PASS.

- [ ] **Step 5: Commit** (explicit paths), `feat(dive-log): show a dive's types in the diver's order`.

### Task 6: Bulk edit

**Files:**
- Modify: `lib/features/dive_log/presentation/pages/bulk_dive_edit_page_collections.dart` (~250): `_diveTypeMembers` sorted by rank in `allTypes` (already in the diver's order from `diveTypesProvider`) rather than `byLabel`; ids missing from `allTypes` sort after, by label. Update the comment above `byLabel`.
- Test: the existing bulk edit dive types test (find with `grep -rl "_diveTypeMembers\|bulkAddDiveTypes\|BulkDiveEdit" test`), add `the existing dive types follow the diver's order`.

- [ ] **Step 1: Write the failing test** with order `['wreck','boat']` and dives tagged boat and wreck: the membership rows read Wreck, Boat.
- [ ] **Step 2: Run it by path to verify it fails.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the file by path.** Expected: PASS.
- [ ] **Step 5: Commit** (explicit paths), `feat(dive-log): bulk edit lists dive types in the diver's order`.

### Finish

- [ ] `dart format .`, `flutter analyze` (whole repo, no issues), the test files touched above by path, and `test/architecture/` only if the hook does not already cover new `lib/` files (it does; skip per memory).
- [ ] After screenshots: restore `/private/tmp/claude-501/s/293136894392/scratchpad/dive_type_order_shots_test.dart` to `test/_pr_shots/`, run with `--update-goldens --dart-define=STAGE=after`, add a shot with a stored order set, copy the PNGs to the scratchpad, delete `test/_pr_shots/`.
