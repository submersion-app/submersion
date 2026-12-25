# Dive Profile Chart Presets Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task (inline, in this session; never subagent-driven). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Turn the one set of default chart switches into named, synced presets per diver that can be picked on the chart, saved from it, and chosen automatically by a rule on dive mode, helium and deco.

**Architecture:** Default stays in the `diver_settings` columns and is read as a preset; named presets live in a new synced table `chart_presets` (shaped like `connection_maps`). One enum names the 36 switches once, and exhaustive `switch` bindings map each to its settings field, its chart state field and its label. The chart state (`profileLegendProvider`) gains the preset in effect and a pending flag; a gate widget on each resolving surface tells it which dive is shown, and a pending deco verdict masks the state itself to depth only.

**Tech Stack:** Flutter, Riverpod 3 (`@riverpod` notifier, `ref.listen`, scoped overrides), Drift (schema rung, synced table), go_router.

**Spec:** `docs/design/specs/2026-12-23-chart-presets-design.md`

## Global Constraints

- Issue #5504, release v1.8.9. PR body: `Closes #5504`. Branch `ericgriffin/build-feature-5504-c40baf`.
- No `diver_settings` column is added, removed or rewritten. A diver with no named preset sees no difference in what the chart shows or in how toggles carry over.
- A preset holds 36 switches and the right axis metric, nothing else. Sources, O2 cell unit, zoom, metric colours and counterdiffusion "show all" stay where they are.
- Config JSON: `{"v":1,"values":{...},"rightAxisMetric":"...","rule":{"modes":[...],"helium":"with|without","deco":"deco|noDeco"}}`. A missing switch reads as `const AppSettings()`'s value; unknown keys survive a rewrite; an unknown `rightAxisMetric` reads as the built-in default; a rule with an unknown key or value never matches.
- Names are trimmed, 1 to 40 characters; duplicates are allowed.
- The deco verdict is Insights' answer: `scanRecordedDecoSignals` for the one dive, then `DecoClassificationService.classify`. Never the on-screen computer's analysis.
- Table in `lib/core/database/tables/`, rung and helper in `lib/core/database/migrations/`, never in `database.dart` beyond the table list, the version and the rung list. Working rung number 466; before the first push, check `origin/main` and every open PR's diff for `from < 46` and take the next free number.
- New strings go in all 12 `lib/l10n/arb/app_*.arb` files, translated, each anchored beside a key of the same group; then `flutter gen-l10n`.
- UI from `docs/developer/ui-conventions.md` (read it before Task 9): theme colours, spacing, radii and icons, no literals. Settings management convention: lower-right extended FAB, inline edit and delete icons, no row overflow menu.
- Files 200 to 400 lines, 800 max. `profile_legend_provider.dart` is at 994, so its state class moves out before anything is added.
- Tests: only the files written or changed, by path; background runs wrapped in `timeout 900`. `dart format .` and `flutter analyze` before each commit. No em-dashes or en-dashes as punctuation; no mention of any AI tool or its maker in any commit, PR or file.
- Check each page with no named presets and with thirty, 40-character names, phone and desktop width.

## Review Focus

1. A stored `config` that is not valid JSON, or is JSON of the wrong shape: the preset still lists, reads as built-in values with no rule, and never throws. Test in Task 1.
2. A dive with no profile, or whose verdict provider throws, under a preset with a deco rule: pending ends, the rule does not match, Default (or a later match) loads. Tests in Tasks 6 and 7.
3. The preset in effect is deleted on another device while its chart is open: the shown dive is resolved again and the chart loads the result, with no stale id left in the state. Test in Task 7.
4. The active diver changes while a chart state is alive: the previous diver's presets are not applied and an unknown preset id falls back to Default. Test in Task 7.
5. Thirty presets with 40-character names in the 280 px chart options menu and on a phone-width list: the menu scrolls, names ellipsize, no overflow. Tests in Tasks 9 and 11.

---

## File Structure

New, domain (`lib/features/dive_log/domain/chart_presets/`):

- `chart_preset_switch.dart`: `ChartPresetSwitch` (36 values), `ChartPresetGroup`.
- `chart_preset.dart`: `ChartPresetValues`, `ChartPresetRule`, `HeliumCondition`, `DecoCondition`, `ChartPreset`, `kDefaultChartPresetId`.
- `chart_preset_codec.dart`: JSON to and from values and rule.
- `chart_preset_resolver.dart`: `ChartPresetDiveFacts`, `DecoVerdict`, `ChartPresetResolution`, `resolveChartPreset`.

New, data:

- `lib/core/database/tables/chart_preset_tables.dart`, `lib/core/database/migrations/helpers/chart_preset_migrations.dart`.
- `lib/features/dive_log/data/repositories/chart_preset_repository.dart`.

New, presentation (`lib/features/dive_log/presentation/chart_presets/`):

- `chart_preset_settings_bindings.dart`, `chart_preset_legend_bindings.dart`, `chart_preset_labels.dart`: the three exhaustive mappings.
- `chart_preset_providers.dart`: repository, list, Default values, surface.
- `chart_preset_session.dart`: the resolve, hold and load logic the notifier delegates to.
- `chart_preset_gate.dart`, `chart_preset_menu_row.dart`, `save_chart_view_dialog.dart`.
- `lib/features/dive_log/presentation/providers/profile_legend_state.dart`: the state class, moved.
- `lib/features/insights/presentation/providers/dive_deco_verdict_provider.dart`.

New, settings (`lib/features/settings/presentation/`):

- `pages/chart_presets_page.dart`, `pages/chart_preset_editor_page.dart`.
- `widgets/chart_presets/chart_preset_tile.dart`, `chart_preset_rule_section.dart`, `chart_preset_switch_groups.dart`, `chart_preset_rule_summary.dart`.

Deleted: `pages/default_visible_metrics_page.dart` and its two tests.

---

### Task 0: Before screenshots

No code. Capture, before any change, the Appearance page (Dive Profile section), the Default Visible Metrics page and the chart options dialog, light mode, phone and desktop width, into the scratchpad as `01-appearance-before.png` and so on. Read the memory notes on dev builds and screenshots first; if a safe capture route is not available, stop and ask the maintainer.

### Task 1: The switch list, values, rule and codec

**Files:**
- Create: `lib/features/dive_log/domain/chart_presets/chart_preset_switch.dart`, `chart_preset.dart`, `chart_preset_codec.dart`
- Test: `test/features/dive_log/domain/chart_presets/chart_preset_codec_test.dart`, `chart_preset_test.dart`

**Interfaces (produces):**

```dart
enum ChartPresetGroup { standard, decompression, gasAnalysis, gradientFactor, markers }

enum ChartPresetSwitch {
  // standard, in today's page order
  temperature, pressure, estimatedTankPressure, heartRate, sac, buoyancy,
  aveloBuoyancy, aveloGasRemaining, computerRmv, trim, events, photoMarkers,
  // decompression
  ceiling, decoZone, decoStops, ascentRateColors, ascentRateLine, ndl, tts,
  gtr, cns, otu,
  // gasAnalysis
  ppO2, ppN2, ppHe, counterdiffusion, gasDensity, o2Cells,
  // gradientFactor
  gf, surfaceGf, meanDepth,
  // markers
  maxDepthMarker, pressureMarkers, gasSwitchMarkers, lateGasSwitches,
  gasTimeline;
  ChartPresetGroup get group;      // by the ranges above
  String get storageKey => name;   // the JSON key; never renamed
}

class ChartPresetValues {            // immutable, == and hashCode by content
  const ChartPresetValues({required this.switches, required this.rightAxisMetric});
  final Map<ChartPresetSwitch, bool> switches;   // always all 36
  final ProfileRightAxisMetric rightAxisMetric;
  bool operator [](ChartPresetSwitch s);
  int get shownCount;
  ChartPresetValues withSwitch(ChartPresetSwitch s, bool on);
  ChartPresetValues withRightAxisMetric(ProfileRightAxisMetric m);
}

enum HeliumCondition { any, withHelium, withoutHelium }
enum DecoCondition { any, deco, noDeco }

class ChartPresetRule {              // immutable, == by content
  const ChartPresetRule({this.modes = const {}, this.helium = HeliumCondition.any,
      this.deco = DecoCondition.any, this.unreadable = false});
  static const none = ChartPresetRule();
  final Set<DiveMode> modes;
  final HeliumCondition helium;
  final DecoCondition deco;
  final bool unreadable;             // an unknown key or value: never matches
  bool get isEmpty;                  // no condition set and not unreadable
  ChartPresetRule copyWith({...});
}

const kDefaultChartPresetId = 'default';

class ChartPreset {                  // immutable, copyWith
  final String id, diverId, name;
  final ChartPresetValues values;
  final ChartPresetRule rule;
  final int sortOrder;
  final DateTime createdAt, updatedAt;
  final Map<String, dynamic> rawConfig;  // as stored, for unknown keys
  bool get isDefault => id == kDefaultChartPresetId;
}

({ChartPresetValues values, ChartPresetRule rule, Map<String, dynamic> raw})
    decodeChartPresetConfig(String json, {required ChartPresetValues builtIn});
String encodeChartPresetConfig(ChartPresetValues values, ChartPresetRule rule,
    {Map<String, dynamic> raw = const {}});
String? validChartPresetName(String input);  // trimmed, or null when empty; cut to 40
```

`builtIn` is passed in because the built-in values come from `AppSettings` (Task 5), which the domain does not import.

- [ ] **Step 1: Write the failing tests.** `chart_preset_codec_test.dart`:
  - `decodes the spec's example`: the spec's JSON gives `temperature` true, `ppO2` false, every other switch from `builtIn`, axis `ppO2`, rule `{ccr}`, `withHelium`, `deco`.
  - `a missing switch reads as the built-in value`.
  - `unknown keys survive a rewrite`: decode `{"v":1,"values":{"temperature":true,"futureLine":true},"future":7,"rule":{}}`, encode with `raw`, decode the JSON: `values.futureLine == true` and `future == 7` are still there.
  - `an unknown rightAxisMetric reads as the built-in one`.
  - `a rule with an unknown key is unreadable`, `a rule with an unknown mode is unreadable`, `a rule with an unknown helium or deco value is unreadable`; each has `isEmpty == false`.
  - `an unreadable rule is written back as it was stored` (the raw `rule` object is kept while `rule.unreadable`).
  - `text that is not JSON reads as built-in values with no rule` and `a JSON array reads the same` (Review Focus 1); neither throws.
  - `encode writes v 1 and only the conditions that are set`: `ChartPresetRule.none` encodes `"rule":{}`.
  - `storage keys are unique and there are 36`.
  `chart_preset_test.dart`: `shownCount` counts true switches; `validChartPresetName('  ') == null`; a 50-character name is cut to 40; `ChartPresetRule(modes: {}).isEmpty`.
- [ ] **Step 2: Run them.** `flutter test test/features/dive_log/domain/chart_presets/chart_preset_codec_test.dart test/features/dive_log/domain/chart_presets/chart_preset_test.dart`. Expected: compile failure, the files do not exist.
- [ ] **Step 3: Implement the three files.** Mode names in JSON are `DiveMode.name`; helium is `with` or `without`; deco is `deco` or `noDeco`; "any" is the key's absence.
- [ ] **Step 4: Run the tests again.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(dive-log): chart preset values, rule and stored form`.

### Task 2: The resolver

**Files:**
- Create: `lib/features/dive_log/domain/chart_presets/chart_preset_resolver.dart`
- Test: `test/features/dive_log/domain/chart_presets/chart_preset_resolver_test.dart`

**Interfaces (produces):**

```dart
enum DecoVerdict { loading, deco, noDeco, none }

class ChartPresetDiveFacts {         // == by content
  const ChartPresetDiveFacts({required this.diveId, required this.mode, required this.hasHelium});
  factory ChartPresetDiveFacts.of(Dive dive);  // hasHelium: any tank with gasMix.he > 0
  final String diveId; final DiveMode mode; final bool hasHelium;
}

sealed class ChartPresetResolution {}
class ChartPresetResolved extends ChartPresetResolution { final String presetId; }  // kDefaultChartPresetId when none matches
class ChartPresetPending extends ChartPresetResolution {}

ChartPresetResolution resolveChartPreset(
    List<ChartPreset> named, ChartPresetDiveFacts facts, DecoVerdict verdict);
```

- [ ] **Step 1: Write the failing tests:** first match in list order wins; no match gives Default; a rule with no condition never matches; an unreadable rule never matches; modes `{}` matches every mode; `withHelium` needs a tank above zero helium and a dive with no tanks is `withoutHelium`; a deco rule with `DecoVerdict.none` does not match; a deco rule reached while `loading` gives `ChartPresetPending` only when its mode and helium conditions match; a mode-only rule earlier in the list wins without ever being pending; the five dives of the spec (OC no-deco reef, CCR trimix deco, gauge, no tanks, no profile) against a list of `[CCR + helium + deco, OC + noDeco, gauge]`.
- [ ] **Step 2: Run** `flutter test test/features/dive_log/domain/chart_presets/chart_preset_resolver_test.dart`. Expected: compile failure.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run again.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(dive-log): pick a chart preset for a dive by its rule`.

### Task 3: Table, rung and repository

**Files:**
- Create: `lib/core/database/tables/chart_preset_tables.dart`, `lib/core/database/migrations/helpers/chart_preset_migrations.dart`, `lib/features/dive_log/data/repositories/chart_preset_repository.dart`
- Modify: `lib/core/database/database.dart` (import, export, table list, `currentSchemaVersion`, the rung list near line 2190), `lib/core/database/migrations/app_database_migrations.dart` (part), `lib/core/database/migrations/ladder/rungs_v454_onward.dart`, `lib/core/database/migrations/before_open_table_backstops.dart`, `lib/core/database/performance_indexes.dart`, `lib/core/database/open_check/expected_structure.dart`
- Test: `test/core/database/migration_v466_chart_presets_test.dart`, `test/features/dive_log/data/repositories/chart_preset_repository_test.dart`

Follow commit `d45b51a7e00` (media_diver_dismissals) file for file, and `ConnectionMaps` for the column shape.

**Interfaces (produces):**

```dart
@DataClassName('ChartPresetRow')
class ChartPresets extends Table {   // id, diverId (Divers, cascade), name, config,
}                                    // sortOrder default 0, createdAt, updatedAt, hlc nullable

class ChartPresetRepository {
  static const String entity = 'chartPresets';
  Stream<void> watchChartPresetsChanges();
  Future<List<ChartPreset>> getAll(String diverId, {required ChartPresetValues builtIn});
  Future<ChartPreset> create({required String diverId, required String name,
      required ChartPresetValues values, ChartPresetRule rule = ChartPresetRule.none,
      String? afterId});
  Future<void> rename(String id, String name);
  Future<void> updateConfig(String id, ChartPresetValues values, ChartPresetRule rule,
      {Map<String, dynamic> raw = const {}});
  Future<void> reorder(String diverId, List<String> orderedIds);
  Future<void> delete(String id);
  Future<void> restore(ChartPreset preset);
}
```

- [ ] **Step 1: Write the failing tests.** Migration test (model on `migration_v462_media_diver_dismissals_test.dart`): a v465 database gains `chart_presets` and `idx_chart_presets_diver`; the helper is idempotent; a fixture without `divers` does not throw. Repository test (model on `connection_map_repository_test.dart`): `create` appends at the end with `sortOrder` one past the last, and with `afterId` lands directly after that row and renumbers the rest; every write marks the row pending for `chartPresets`; `rename` and `updateConfig` on a deleted id write nothing and mark nothing; `reorder` writes 0..n-1 in the given order and marks only rows whose order changed; `delete` logs a tombstone; `restore` puts the row back with its id and removes the tombstone in one transaction; `getAll` orders by `sortOrder` then `name`, returns only that diver's rows, and returns a row whose `config` is not JSON with built-in values and no rule; deleting the diver removes the rows.
- [ ] **Step 2: Run** both files by path. Expected: compile failure.
- [ ] **Step 3: Implement.** The helper is `_assertChartPresetSchema()`: create the table when `divers` exists and `chart_presets` does not, then `CREATE INDEX IF NOT EXISTS idx_chart_presets_diver ON chart_presets(diver_id, sort_order)`. Rung comment and rung-list comment say what the table is, that it is synced, that the floor does not move, and which numbers open PRs hold. Every repository UPDATE has its `markRecordPending(entityType: 'chartPresets', ...)` as a plain statement in the same block as the write (the child-write scanner reads literals).
- [ ] **Step 4: Regenerate** with `dart run build_runner build --delete-conflicting-outputs` in the background, unfiltered; wait for the task to exit. Then run `dart run tool/generate_sql_column_notes.dart` and keep its output if `sql_column_notes.generated.dart` changed (the new table's doc comments feed it).
- [ ] **Step 5: Run the two test files.** Expected: PASS.
- [ ] **Step 6: Commit** `feat(database): chart_presets table (v466)`.

### Task 4: Sync registration and the repo-wide guards

**Files:**
- Modify: `lib/core/data/repositories/sync_repository.dart` (`hlcTargets`), `lib/core/database/change_log/change_log_policy.dart` (`changeLogTables`: tracked; no parent entry, as `connection_maps` has none), `lib/core/services/sync/sync_data_serializer.dart` (every arm `connectionMaps` has: field, constructor default, `toJson`, `fromJson`, the keyed table list, export, `fetchRecord`, `fetchRecords`, `upsertRecord`, `upsertRecords`, the id-lookup arm, `syncTableFor`, `deleteRecord`, `_exportChartPresets`), `lib/core/services/sync/sync_service.dart` (the apply order beside `connectionMaps` with `hasUpdatedAt: true`, `entityHasUpdatedAt`, and a parent ref on `diverId` if `connectionMaps` has one), `lib/features/divers/data/repositories/diver_merge_repository.dart` (wherever `connection_maps` or `field_presets` is handled), `lib/features/settings/presentation/conflicts/catalogue/` (a label and kind for `config`, reusing existing labels for `name`, `sortOrder`, `diverId` and the timestamps)
- Modify (guards): `test/architecture/agent_write_coverage_exempt.dart` (the repository, reason: which lines a chart draws, screen state), `test/features/agent_access/data/records/record_catalog_guard_test.dart` (`_unexposedTables`, same reason), `test/core/services/sync/sync_parent_refs_completeness_test.dart` (`'chart_presets': 'chartPresets'`), `test/core/services/sync/sync_data_serializer_batch_coverage_test.dart`, `test/architecture/repository_tick_stream_test.dart` (the new `watch` stream), `tool/demo_data/src/checks/coverage_check.dart` (excluded: a diver's own chart setups, the demo ships none)
- Test: `test/core/services/sync/chart_presets_sync_round_trip_test.dart`

- [ ] **Step 1: Write the failing round trip test** on `connection_maps_sync_round_trip_test.dart`: upsert, fetch, rename by upsert, delete; batch upsert and fetch; `SyncService.entityHasUpdatedAt['chartPresets']` is true; `const SyncData().toJson()` has the key; `SyncData.fromJson` of a payload with no `chartPresets` key gives an empty list (an older peer's payload).
- [ ] **Step 2: Run it.** Expected: FAIL (unknown entity).
- [ ] **Step 3: Register the entity** in every place listed. Grep the backup and restore services for a table allow-list; add `chart_presets` if one exists (a whole-file backup needs nothing). Read the sync apply path for an unknown top-level key and for an unknown entity type in a changeset, and write one sentence in the PR on what an older build does with `chartPresets` (the spec asks for this to be confirmed, not assumed).
- [ ] **Step 4: Run** the round trip test and, each by path, the six guard files named above plus `test/core/services/sync/media_clock_guard_test.dart` and `test/features/settings/presentation/conflicts/conflict_field_catalogue_coverage_test.dart`. Expected: PASS. Fix whatever a guard names.
- [ ] **Step 5: Commit** `feat(sync): sync chart presets between a diver's devices`.

### Task 5: Chart state fields and the three bindings

**Files:**
- Create: `lib/features/dive_log/presentation/providers/profile_legend_state.dart` (moved from the provider file, which re-exports it), `lib/features/dive_log/presentation/chart_presets/chart_preset_settings_bindings.dart`, `chart_preset_legend_bindings.dart`
- Modify: `profile_legend_provider.dart`, `lib/features/settings/presentation/providers/settings_providers.dart` (one setter), `lib/features/dive_log/presentation/providers/chart_tank_pressures_provider.dart:112`, `dive_profile_chart_host.dart:215`, `fullscreen_profile_page.dart:294`, `dive_profile_panel.dart:336`
- Test: `test/features/dive_log/presentation/chart_presets/chart_preset_bindings_test.dart`

**Interfaces (produces):**

```dart
// ProfileLegendState, new fields (copyWith, ==, hashCode):
final String presetId;                               // default kDefaultChartPresetId
final bool presetPending;                            // default false
final ProfileRightAxisMetric? presetRightAxisMetric; // default null
final bool showEstimatedTankPressure;                // default true

// effectiveRightAxisMetricOf: hidden ? null
//   : state.rightAxisMetric ?? state.presetRightAxisMetric ?? defaultMetric

// SettingsNotifier
Future<void> updateChartDefaults(AppSettings Function(AppSettings) change) => _update(change);

// chart_preset_settings_bindings.dart
extension ChartPresetSwitchSettings on ChartPresetSwitch {
  bool settingsValue(AppSettings s);                 // exhaustive switch
  AppSettings writeSetting(AppSettings s, bool on);  // exhaustive switch, copyWith
}
ChartPresetValues chartPresetValuesOfSettings(AppSettings s);
AppSettings settingsWithChartPresetValues(AppSettings s, ChartPresetValues v);
final ChartPresetValues builtInChartPresetValues;    // of const AppSettings()

// chart_preset_legend_bindings.dart
extension ChartPresetSwitchLegend on ChartPresetSwitch {
  bool legendValue(ProfileLegendState s);
  ProfileLegendState writeLegend(ProfileLegendState s, bool on);
}
ChartPresetValues chartPresetValuesOfLegend(ProfileLegendState s,
    {required ProfileRightAxisMetric fallbackAxis});
ProfileLegendState legendWithChartPreset(ProfileLegendState s, String presetId,
    ChartPresetValues v);  // 36 switches, presetRightAxisMetric, clears rightAxisMetric, sets presetId
ProfileLegendState legendMaskedForPending(ProfileLegendState s);  // every switch off but
    // estimatedTankPressure; presetPending true; nothing else touched
ProfileLegendState legendWithSwitchesOf(ProfileLegendState current, ProfileLegendState from);
bool legendDiffersFromPreset(ProfileLegendState s, ChartPresetValues v);  // ignores rightAxisHidden
```

Settings fields per switch: `ceiling` is `showCeilingOnProfile`, `decoStops` is `showDecoStopsOnProfile`, `ndl` is `showNdlOnProfile`, `ascentRateColors` is `showAscentRateColors`, `maxDepthMarker` is `showMaxDepthMarker`, `pressureMarkers` is `showPressureThresholdMarkers`, `o2Cells` is `defaultShowO2CellMv`, `gasDensity` is `defaultShowGasDensity`, `gasTimeline` is `defaultShowGasTimeline`; every other switch is `defaultShow<Name>`. Legend fields: `pressureMarkers` is `showPressureMarkers`, `gasDensity` is `showDensity`, `o2Cells` is `showO2Cells`, `gasTimeline` is `showGas`, `estimatedTankPressure` is the new field; the rest are `show<Name>`.

- [ ] **Step 1: Write the failing test.** For every `ChartPresetSwitch`: writing true then false through each binding reads back, and changes no other switch (compare the full values before and after); `chartPresetValuesOfSettings(const AppSettings())` equals `builtInChartPresetValues` and has `ndl` and `pressure` true; `settingsWithChartPresetValues` then `chartPresetValuesOfSettings` round-trips a values object with every switch flipped; `legendWithChartPreset` sets `presetId`, clears a session `rightAxisMetric`, keeps `rightAxisHidden`, `showTankPressure`, `ndlSource`, `showComputedEvents`, `showAnnotations`, `showPlannedProfile`, `zoomTimeOnly`; `legendMaskedForPending` leaves depth only and keeps `showEstimatedTankPressure`; `legendWithSwitchesOf` restores a masked state exactly; `legendDiffersFromPreset` is false right after a load, true after one toggle, false when only `rightAxisHidden` changed, true when the session axis pick differs from the preset's.
- [ ] **Step 2: Run it.** Expected: compile failure.
- [ ] **Step 3: Move `ProfileLegendState`** to its own file unchanged, export it from `profile_legend_provider.dart`, then add the four fields. In `build()`, seed `showEstimatedTankPressure` from `defaultShowEstimatedTankPressure` and `presetRightAxisMetric` stays null (Task 7 changes the seeding).
- [ ] **Step 4: Implement the bindings and the setter.** Move the readers: `chart_tank_pressures_provider` watches `profileLegendProvider.select((s) => s.showEstimatedTankPressure)`; the three surfaces read `showMaxDepthMarker` and `showPressureMarkers` from the legend state in place of the two settings providers. Grep `lib` and `test` for `showMaxDepthMarkerProvider` and `showPressureThresholdMarkersProvider`: remove the two providers and their overrides in the Home and planner scopes if nothing else reads them (both scopes' legends already hold the two markers off).
- [ ] **Step 5: Run** the bindings test and, by path, `test/features/dive_log/presentation/providers/profile_legend_provider_test.dart`, `profile_legend_right_axis_pick_test.dart`, and any test file the moved providers break (`flutter analyze` lists them). Expected: PASS.
- [ ] **Step 6: Commit** `refactor(dive-log): one list of chart switches bound to settings and chart state`.

### Task 6: Providers

**Files:**
- Create: `lib/features/dive_log/presentation/chart_presets/chart_preset_providers.dart`, `lib/features/insights/presentation/providers/dive_deco_verdict_provider.dart`
- Modify: `lib/app.dart` (one `ref.listenManual(chartPresetsProvider, (_, _) {})` beside the other keepers), `test/architecture/provider_tick_build_smoke_test.dart` (list the new provider)
- Test: `test/features/dive_log/presentation/chart_presets/chart_preset_providers_test.dart`, `test/features/insights/presentation/providers/dive_deco_verdict_provider_test.dart`

**Interfaces (produces):**

```dart
final chartPresetRepositoryProvider = Provider<ChartPresetRepository>(...);
/// The active diver's named presets in list order. Not autoDispose.
final chartPresetsProvider = FutureProvider<List<ChartPreset>>(...);  // invalidateSelfWhen(watch...), validatedCurrentDiverIdProvider
/// Default, read from the settings columns (a select of the 37 fields).
final defaultChartPresetValuesProvider = Provider<ChartPresetValues>(...);

enum ChartPresetSurface { full, listOnly, none }
final chartPresetSurfaceProvider = Provider<ChartPresetSurface>((_) => ChartPresetSurface.full);

/// true deco, false no deco, null no verdict (no profile, a plan, or unjudged).
final diveDecoVerdictProvider = FutureProvider.autoDispose.family<bool?, String>(...);
```

- [ ] **Step 1: Write the failing tests.** Verdict provider, on a test database: a dive with a recorded deco stop event gives true; one with a recorded no-deco signal gives false; one with no profile gives null; one needing the analysis returns `classify`'s answer (seed `DecoClassificationCacheRepository` with a matching entry so no analysis runs). List provider: returns the active diver's rows only, refreshes after a repository write, returns `[]` with no diver. Default values provider: reflects a settings change to one switch and does not rebuild for an unrelated setting (count builds with a listener).
- [ ] **Step 2: Run them.** Expected: compile failure.
- [ ] **Step 3: Implement.** The verdict provider calls `scanRecordedDecoSignals(statsScoped: false, onlyDiveIds: {diveId})`, answers from `recordedDeco` and `recordedNoDeco`, and passes `needsCompute` to `const DecoClassificationService().classify(ref, ...)`.
- [ ] **Step 4: Run again.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(dive-log): providers for chart presets and a dive's deco verdict`.

### Task 7: The chart state learns presets

**Files:**
- Create: `lib/features/dive_log/presentation/chart_presets/chart_preset_session.dart`
- Modify: `lib/features/dive_log/presentation/providers/profile_legend_provider.dart`
- Test: `test/features/dive_log/presentation/providers/profile_legend_presets_test.dart`

**Interfaces (produces), on `ProfileLegend`:**

```dart
/// A surface showing [facts.diveId]. A no-op when that dive is already shown.
void announceDive(Object gate, ChartPresetDiveFacts facts);
/// The surface is gone. When no gate is left on the shown dive, the most
/// recently announced remaining gate's dive is shown again (in a microtask).
void releaseGate(Object gate);
/// Whether announcing [facts] now would load another preset or go pending.
/// Reads only; safe during build.
bool wouldChangeFor(ChartPresetDiveFacts facts);
/// A pick by hand. Loads the stored values now; ends any pending wait.
void loadPreset(String presetId);
/// After a save from the chart: [presetId] is in effect, nothing else moves.
void markSavedAs(String presetId);
```

Behaviour, each line a test:

- `build()` no longer watches the 36 switch defaults. It still watches the sources and the two zoom flags, and seeds the switches from the stored values of the preset in effect (Default on a fresh notifier). `reset()` keeps working.
- A diver with no named presets: `announceDive` for any dive leaves the state identical (`==`) to before; toggles survive from dive to dive.
- Carry-over: dive A calls for X (loaded), dive B calls for X: nothing is touched, a toggle made on A is still on. Dive C calls for Y: Y loads.
- Loading sets the 36 switches and `presetRightAxisMetric`, clears the session axis pick, keeps sources, per-tank toggles, `showComputedEvents`, `showAnnotations`, `showPlannedProfile`, zoom, `rightAxisHidden`.
- A fresh notifier whose first announced dive calls for X ends with X's values and `presetId == X`.
- Pending: a deco rule reached with no verdict yet gives `presetPending == true` and depth only; when the verdict lands, the preset loads once and `presetPending` is false. If it resolves to the preset the previous dive called for, the state equals the state before the mask exactly. A verdict that is null, or a provider error, ends pending and the rule does not match (Review Focus 2). The verdict provider is not read at all when no preset reached needs it.
- Presets still loading when a dive is announced is pending too, and ends when the list loads.
- Announcing another dive while pending drops the wait, restores the held toggles, then resolves the new dive against the last settled "called for".
- A toggle made while pending is overwritten when pending ends; a source change made while pending survives.
- `loadPreset` does not change what the previous dive "called for": after a hand pick of Z on a dive calling for X, the next dive calling for X keeps Z, and the next dive calling for Y loads Y. Picking the preset in effect again reloads its stored values.
- Resolved once per showing: changing the facts of the shown dive and announcing it again from a second gate changes nothing; after every gate on it is released, announcing it resolves again.
- `releaseGate` of the top surface with another gate still registered on a different dive shows that dive again.
- Stored values of the preset in effect change and differ from the chart's: the state resets to them (as a settings change re-seeds the chart today). They change to what the chart already shows (a save from the chart): the state object is untouched.
- The preset in effect is deleted, or the list's rules or order change: the shown dive is resolved again; the result loads when it differs from "called for" or when the preset in effect no longer exists (Review Focus 3).
- The preset list is replaced by another diver's: an unknown `presetId` falls back to Default's values (Review Focus 4).

- [ ] **Step 1: Write the failing tests** above, with a `ProviderContainer` overriding `chartPresetsProvider`, `diveDecoVerdictProvider` and the settings the legend reads (follow `profile_legend_provider_test.dart` for the settings override), and restoring nothing global.
- [ ] **Step 2: Run** `flutter test test/features/dive_log/presentation/providers/profile_legend_presets_test.dart`. Expected: FAIL (methods missing).
- [ ] **Step 3: Implement.** `ChartPresetSession` holds the private bookkeeping (registered gates in announce order, the shown dive, "called for", the held state, the verdict subscription) and the pure decisions; the notifier owns every `state =` write and every `ref` call. A state write from `releaseGate` runs in a microtask and checks `ref.mounted`, because a widget's `dispose` must not write a provider.
- [ ] **Step 4: Run** the new file and the six existing `profile_legend_*_test.dart` files by path. Expected: PASS.
- [ ] **Step 5: Commit** `feat(dive-log): the chart loads the preset a dive calls for`.

### Task 8: The gate, and the surfaces that resolve

**Files:**
- Create: `lib/features/dive_log/presentation/chart_presets/chart_preset_gate.dart`
- Modify: `dive_profile_chart_host.dart:458`, `fullscreen_profile_page.dart:524`, `dive_profile_panel.dart:377` (wrap the `DiveProfileChart` in the gate, with the hydrated `Dive` each build already holds), `latest_profile_chart_scope.dart` and `logged_dive_chart.dart` (override `chartPresetSurfaceProvider` with `none`), `lib/features/pop_out/presentation/pop_out_app.dart` (override with `listOnly`)
- Test: `test/features/dive_log/presentation/chart_presets/chart_preset_gate_test.dart`

**Interfaces (produces):** `ChartPresetGate({required Dive dive, required Widget child})`, a `ConsumerStatefulWidget`.

- [ ] **Step 1: Write the failing widget tests.** With no named presets the child is visible on the very first frame and `announceDive` ran after it. A dive that calls for another preset: the child is mounted but not painted on the first frame (find it with `skipOffstage: false`, check `Visibility.visible` is false), and visible with the new preset's values on the next. The child's `State` is the same object across the hold (no remount). Changing `dive` to one that calls for the same preset never hides the child. Two gates on the same dive announce it once. Surface `none`: the child is returned untouched and nothing is announced. Disposing the gate calls `releaseGate`.
- [ ] **Step 2: Run it.** Expected: compile failure.
- [ ] **Step 3: Implement.** The gate always returns `Visibility.maintain(visible: !hold, child: child)` so the child keeps its place in the tree; it asks `wouldChangeFor` in `build` while its dive is not yet announced, announces in a post-frame callback, then `setState`. It captures the notifier in `initState` for use in `dispose`.
- [ ] **Step 4: Run** the gate test, and by path `test/features/dive_log/presentation/widgets/dive_profile_chart_host*_test.dart` files that `flutter analyze` or a quick grep shows touch the three surfaces. Expected: PASS.
- [ ] **Step 5: Commit** `feat(dive-log): dive pages tell the chart which dive they show`.

### Task 9: Chart presets page, routes and the Appearance page

**Files:**
- Create: `lib/features/settings/presentation/pages/chart_presets_page.dart`, `widgets/chart_presets/chart_preset_tile.dart`, `widgets/chart_presets/chart_preset_rule_summary.dart`
- Modify: `lib/core/router/app_router.dart:1877` (`chart-presets` named `chartPresets`, child `:presetId` named `chartPresetEditor`; `default-metrics` becomes a redirect to `/settings/chart-presets`), `section_appearance_page.dart` (the row, and remove the right axis dropdown, the five marker switches and `_visibleMetricToggles`), all 12 ARB files, `docs/developer/navigation.md`
- Delete: `default_visible_metrics_page.dart`
- Test: `test/features/settings/presentation/pages/chart_presets_page_test.dart`; update `section_appearance_page_test.dart`

**Interfaces (produces):** `String chartPresetRuleSummary(AppLocalizations l10n, ChartPresetRule rule)`: "Picked by hand" for an empty rule, the conditions joined with the locale's list separator otherwise, and a "needs a newer version" line for an unreadable rule.

- [ ] **Step 1: Write the failing tests.** No named presets: the help line, one Default row with "Used when no rule matches", no drag handle and no delete on it, the extended "Add preset" FAB. Three presets: rows in order with the rule in words and "N shown"; exactly two actions per row. Delete removes the row and shows a snack bar whose Undo restores it at the same place with the same id. Add asks for a name, rejects an empty one, creates the preset with Default's values and no rule at the end, and goes to its editor. Dragging the second row to first calls `reorder` with the new order. Thirty presets with 40-character names at 360 px wide: no overflow exception, the last row clears the FAB (Review Focus 5). Appearance page: the row reads "Chart presets" with the count as subtitle, and the right axis dropdown and the five marker switches are gone. `/settings/default-metrics` lands on the Chart presets page.
- [ ] **Step 2: Run** the two files. Expected: FAIL.
- [ ] **Step 3: Implement** on the Dive Roles page's shape (`SliverReorderableList`, `kFabListPadding`, the snack bar read through the container with the diver check, `persist: false`). Default is a fixed row after the list, outside the reorderable sliver. Add the strings to every ARB and run `flutter gen-l10n`.
- [ ] **Step 4: Run** the two files and, by path, `test/l10n` guard files that scan new strings. Expected: PASS.
- [ ] **Step 5: Commit** `feat(settings): a Chart presets page in place of Default Visible Metrics`.

### Task 10: Preset editor

**Files:**
- Create: `lib/features/settings/presentation/pages/chart_preset_editor_page.dart`, `widgets/chart_presets/chart_preset_rule_section.dart`, `widgets/chart_presets/chart_preset_switch_groups.dart`, `lib/features/dive_log/presentation/chart_presets/chart_preset_labels.dart`
- Modify: all 12 ARB files (reuse the existing switch label and subtitle keys of the old page and the Appearance page; new keys only for the rule, the group and the editor)
- Delete: `test/features/settings/presentation/pages/default_visible_metrics_page_test.dart`, `default_visible_metrics_page_gtr_test.dart` (their cases move here)
- Test: `test/features/settings/presentation/pages/chart_preset_editor_page_test.dart`

**Interfaces (produces):** `extension ChartPresetSwitchLabels on ChartPresetSwitch { String label(AppLocalizations l); String? subtitle(AppLocalizations l); }` and `String chartPresetGroupTitle(AppLocalizations l, ChartPresetGroup g)`.

- [ ] **Step 1: Write the failing tests.** Default (`/settings/chart-presets/default`): no name field, no "Use automatically" section, no Duplicate; all 36 switches in five groups in the spec's order; toggling one writes that settings field and only that one; the right axis dropdown writes `defaultRightAxisMetric`; the GTR and estimated tank pressure cases from the deleted tests. A named preset: the name field saves on submit, an empty name is rejected and the old one kept; each mode chip, the helium choice and the deco choice write the rule at once; the sentence under them changes with the rule and reads "picked by hand" with none; an unreadable rule shows its notice and is not overwritten by a switch toggle; a switch toggle writes the config and keeps unknown keys; Duplicate creates "<name> copy" directly after the original with the same values and no rule, and opens it. An id that does not exist shows a not-found body with a way back. Phone and desktop width, 40-character name: no overflow.
- [ ] **Step 2: Run it.** Expected: FAIL.
- [ ] **Step 3: Implement.** One editor body takes a `ChartPresetValues` and two callbacks, so Default (through `updateChartDefaults`) and a named preset (through the repository) share every row.
- [ ] **Step 4: Run** the file and the `test/l10n` guards by path. Expected: PASS.
- [ ] **Step 5: Commit** `feat(settings): edit a chart preset and its rule`.

### Task 11: The preset row in the chart options dialog

**Files:**
- Create: `lib/features/dive_log/presentation/chart_presets/chart_preset_menu_row.dart`, `save_chart_view_dialog.dart`
- Modify: `chart_options_dialog.dart` (the row above the sections; the file is at 781 lines, so nothing else goes in it), all 12 ARB files
- Test: `test/features/dive_log/presentation/widgets/chart_options_preset_row_test.dart`, `test/features/dive_log/presentation/chart_presets/save_chart_view_dialog_test.dart`

- [ ] **Step 1: Write the failing tests.** Surface `full`: the row names the preset in effect; "edited" appears after one toggle and goes after picking the preset again; the menu lists the presets in order with Default last and a check on the one in effect, then "Save current view" and "Manage presets". Picking one loads it. "Manage presets" closes the dialog and goes to `/settings/chart-presets`. Surface `listOnly`: presets only. Surface `none`: no row. While `presetPending`, the row shows a progress mark and no "edited". Thirty presets: the menu scrolls inside the screen and long names ellipsize (Review Focus 5). Save dialog: "new" with a name creates a preset with no rule at the end holding all 36 current values, including switches the dialog hides for this dive, and it becomes the one in effect; "replace" preselects the preset in effect, keeps the target's name and rule, and can replace Default (one settings write); after either, the chart state object is unchanged apart from `presetId` and "edited" is gone; an empty name is rejected.
- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement.** A save awaits the write, then the refreshed `chartPresetsProvider.future`, then calls `markSavedAs`, so the list already holds the id the state names.
- [ ] **Step 4: Run** the two files and `chart_options_dialog_rows_test.dart` by path. Expected: PASS.
- [ ] **Step 5: Commit** `feat(dive-log): pick and save chart presets from the chart options`.

### Task 12: Docs, whole-branch checks, after screenshots

- [ ] Update `docs/user/dive-profiles.md` and `docs/user/planning.md` where they name Default Visible Metrics; run `python3.14 scripts/checks/check_docs_links.py`.
- [ ] `dart format .`, then `flutter analyze` on the whole repo. Expected: no issues.
- [ ] Run by path every test file this branch added or changed (one command, background, `timeout 900`).
- [ ] Re-check the rung number against `origin/main` and open PRs; renumber the rung, the helper comment, the test file name and `currentSchemaVersion` if it was taken.
- [ ] After screenshots of the same screens as Task 0, plus the Chart presets page (empty and with presets), the editor, the dialog row and menu, and the save dialog, at phone and desktop width.
- [ ] Commit `docs(dive-log): chart presets in the user guide`.
