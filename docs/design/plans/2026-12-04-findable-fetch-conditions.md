# Findable Fetch Conditions Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make "Fetch Conditions for All Dives" reachable from every dive list view, and offer a fetch for imported dives on the import summary.

**Architecture:** One shared menu item (value, widget, handler) replaces Table view's inline entry and is added to the Detailed/Compact menus. The import summary gets a row driven by a live candidate count (a repository change stream re-counted by `BulkConditionsService`), which runs the existing `showFetchConditionsFlow` restricted to the imported dives with its confirm dialog skipped.

**Tech Stack:** Flutter, Riverpod, Drift, gen-l10n.

**Spec:** `docs/design/specs/2026-12-04-findable-fetch-conditions-design.md` (issue #5336)

## Global Constraints

- Only empty weather fields are ever filled; no change to `BulkConditionsService.run` or the candidate query.
- New strings are l10n keys translated into all 12 locales (ar, de, en, es, fr, he, hu, it, ja, nl, pt, zh).
- UI styling from the APIs in `docs/developer/ui-conventions.md`; no literals beyond what neighbouring menu items already use.
- No em-dashes in code, comments or strings.

## Review Focus

1. **Imported dives saved to another profile:** the row counts and fetches them too (scope by `diveIds` only, `diverId` null). Test in Task 4.
2. **The count changes while the summary is open** (a fetch completes, or Match Sites gives dives a location): the row updates or disappears. Tests in Tasks 1 and 4.
3. **The count stream fails:** the row stays hidden; the summary still renders. Test in Task 4.
4. **A large import** (thousands of ids): the count binds ids in `kSeriesIdChunkSize` chunks already; the provider key is the sorted joined id string. Covered by the existing chunking tests; no new test.
5. **Both list menus (phone app bar and desktop master pane) in both Detailed and Compact views:** each shows the entry and runs a logbook-wide fetch. Tests in Task 3.

---

### Task 1: Live candidate count

**Files:**
- Modify: `lib/features/dive_log/data/repositories/dive_repository_impl.dart` (next to `countDivesNeedingConditions`, ~1361)
- Modify: `lib/features/weather/data/services/bulk_conditions_service.dart`
- Modify: `lib/features/weather/presentation/providers/weather_providers.dart`
- Test: `test/features/weather/data/services/bulk_conditions_service_test.dart`

**Interfaces:**
- Produces: `Stream<void> DiveRepository.watchConditionsInputs()`: ticks on writes to `dives` or `dive_sites` (`_db.tableUpdates(TableUpdateQuery.onAllTables([_db.dives, _db.diveSites]))`).
- Produces: `Stream<int> BulkConditionsService.watchCandidateCount({Set<String>? diveIds})`: emits `countCandidates(diveIds:)` once at listen, then again after every repository tick (an `async*` generator; no new dependency).
- Produces: `importedDivesMissingConditionsCountProvider`: `StreamProvider.autoDispose.family<int, String>` keyed by `importedDivesFindingsKey(ids)` (sorted, comma-joined); an empty key means no ids and yields 0.

- [ ] **Step 1: Write the failing test** `watchCandidateCount re-counts when a dive gains a location`: seed one logged dive with no weather, no site and no GPS fix; listen to `watchCandidateCount(diveIds: {id})`; expect first emission `0`; write entry latitude/longitude on the dive; expect next emission `1`. Use the file's existing seeding helpers and `expectLater(stream, emitsInOrder([0, 1]))`.
- [ ] **Step 2: Run** `flutter test test/features/weather/data/services/bulk_conditions_service_test.dart`; expect FAIL (method not defined).
- [ ] **Step 3: Implement** the repository stream, service stream and provider as above.
- [ ] **Step 4: Run** the same file; expect PASS.
- [ ] **Step 5: Commit** `feat(weather): live count of dives missing conditions`.

### Task 2: Flow without the confirm dialog

**Files:**
- Modify: `lib/features/weather/presentation/widgets/fetch_conditions_flow.dart`
- Test: `test/features/weather/presentation/widgets/fetch_conditions_flow_test.dart`

**Interfaces:**
- Produces: `showFetchConditionsFlow({..., bool confirm = true})`. With `confirm: false` the count still runs (it seeds the progress total and the none-needed snackbar), the confirm dialog is not shown, and the run starts at once.

- [ ] **Step 1: Write the failing test** `confirm: false runs straight to progress`: with a service answering 2 candidates, start the flow with `diveIds: {'a','b'}, confirm: false`, pump; expect no `diveLog_fetchConditions_confirmTitle` text, expect the run was called with `{'a','b'}`, and the summary dialog shows.
- [ ] **Step 2: Run** the file; expect FAIL (no such parameter).
- [ ] **Step 3: Implement** the parameter; skip the dialog block when `!confirm`. Update the doc comment.
- [ ] **Step 4: Run** the file; expect PASS.
- [ ] **Step 5: Commit** `feat(weather): let the conditions flow skip its confirm`.

### Task 3: Shared menu item in every list view

**Files:**
- Create: `lib/features/weather/presentation/widgets/fetch_conditions_menu_item.dart`
- Modify: `lib/features/dive_log/presentation/pages/dive_list_page.dart` (replace inline item and `_fetchAllConditions`)
- Modify: `lib/features/dive_log/presentation/widgets/dive_list_content.dart` (both menus: after `match_sites` items ~1757 and ~1967; both `onSelected` handlers)
- Test: `test/features/dive_log/presentation/widgets/dive_list_fetch_conditions_test.dart`

**Interfaces:**
- Produces: `const String fetchConditionsMenuValue = 'fetch_conditions';`
- Produces: `PopupMenuItem<String> fetchConditionsMenuItem(BuildContext context, {double? iconSize})`: `Icons.cloud_download_outlined`, 12 px gap, `Flexible(Text(l10n.diveLog_listPage_menuFetchConditions))`, matching the existing rows.
- Produces: `Future<void> fetchConditionsForLogbook(BuildContext context, WidgetRef ref)`: reads `validatedCurrentDiverIdProvider.future`, returns if unmounted, runs `showFetchConditionsFlow(context:, service: ref.read(bulkConditionsServiceProvider), diverId:)`. Callers wrap it in `logFailure(...)`.

- [ ] **Step 1: Write the failing tests**, one per menu: `detailed view phone menu offers Fetch Conditions for All Dives` and `compact view desktop menu offers Fetch Conditions for All Dives`. Each pumps the list in that mode at that width with a `_RecordingService` (candidates 3), opens the ⋮ menu, taps the entry, taps Fetch in the confirm; expects `service.scopes` to contain a `null` scope (the whole logbook).
- [ ] **Step 2: Run** the file; expect FAIL (entry not found).
- [ ] **Step 3: Implement** the shared file; use it in all three menus and handlers.
- [ ] **Step 4: Run** the file; expect PASS, including the existing Table-view and selection tests.
- [ ] **Step 5: Commit** `feat(dive-log): fetch conditions from every dive list view`.

### Task 4: Import summary row

**Files:**
- Create: `lib/features/import_wizard/presentation/widgets/import_conditions_tile.dart`
- Modify: `lib/features/import_wizard/presentation/widgets/import_summary_step.dart` (after the data-quality `Consumer`, ~328)
- Modify: `lib/l10n/arb/app_en.arb`
- Test: `test/features/import_wizard/presentation/widgets/import_conditions_tile_test.dart`

**Interfaces:**
- Consumes: `importedDivesMissingConditionsCountProvider` (Task 1), `showFetchConditionsFlow(confirm: false)` (Task 2).
- Produces: `ImportConditionsTile({required List<String> importedDiveIds})`, a `ConsumerWidget`. Renders `SizedBox.shrink()` unless the count is data and above 0; otherwise a dense `ListTile` like the data-quality row: leading `Icons.cloud_download_outlined`, title `importSummary_conditionsMissing(count)`, subtitle `TileSubtitleAction(label: importSummary_fetchConditions)`, which runs the flow with `diveIds: importedDiveIds.toSet()`, `confirm: false`, no `diverId`.
- Strings (en): `importSummary_conditionsMissing`: `{count, plural, =1{1 dive is missing conditions} other{{count} dives are missing conditions}}`; `importSummary_fetchConditions`: `Fetch conditions`. Both with `@` descriptions naming issue #5336.

- [ ] **Step 1: Write the failing tests** (override `importedDivesMissingConditionsCountProvider` with a `StreamController`, and `bulkConditionsServiceProvider` with a recording fake):
  - `hidden while the count is zero, loading or failed`
  - `shows the count and hides once it drops to zero` (emit 3, expect "3 dives are missing conditions"; emit 0, expect nothing)
  - `Fetch conditions runs for the imported dives without confirming`: tap; expect no confirm title, the fake's run scope equals the imported ids and its `diverId` is null.
- [ ] **Step 2: Run** the file; expect FAIL.
- [ ] **Step 3: Implement** the tile and place it in `_SuccessView` behind `if (importedDiveIds.isNotEmpty)`; add the en strings; run `flutter gen-l10n`.
- [ ] **Step 4: Run** the new file and `test/features/import_wizard/presentation/widgets/import_summary_step_test.dart`; expect PASS.
- [ ] **Step 5: Commit** `feat(import-wizard): offer to fetch conditions after an import`.

### Task 5: Translations

**Files:**
- Modify: the 11 non-English `lib/l10n/arb/app_*.arb` files and the generated `app_localizations_*.dart`

- [ ] **Step 1:** Add both keys to each locale, keeping the plural shape and wording consistent with that locale's existing `diveLog_fetchConditions_*` strings.
- [ ] **Step 2:** `flutter gen-l10n`; run the l10n checks the pre-push hook names for staleness.
- [ ] **Step 3: Commit** `i18n: translate the import conditions row`.

### Finish

- [ ] `dart format .`, `flutter analyze`, then the changed test files by path.
