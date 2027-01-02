# Insights map step 6 (time and comparison) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans (inline, chosen by the build-feature workflow) to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a time slider, a two-group comparison, a Grid layer, an Area totals layer and saved map views to the Insights map (issue #6431, part of #5870).

**Architecture:** The map reads one filter of its own, `insightsMapFilterProvider`: the Insights filter narrowed by the slider's range. Every map read takes it, and a guard test fails on any that does not, so each layer follows the slider as it already follows a date range. While the range is narrowed, a second "ruler" read under the Insights filter alone sets the Sites layer's and the Grid's scales, so sizes and classes hold still. Compare is one new read merged into the Sites layer's site list; Grid and Area totals are worked out in Dart from the site totals; saved views are a synced table on the model of `chart_presets`, with each layer declaring its options so a view can write them out and read them back.

**Tech Stack:** Flutter, Riverpod 3 (legacy `StateProvider`), Drift `customSelect`, flutter_map 8, latlong2.

**Spec:** `docs/design/specs/2027-01-02-insights-map-time-comparison-design.md` (program: `2026-12-18-insights-map-design.md`; steps 3 to 5 and their "Settled in review" sections beside it).

## As built

This plan is the record of how the work was laid out, not a description of
the code. Where the two differ the code and the spec are right; the spec's
"Settled while building" gives the reasons. What changed from the text
below:

- **Two named providers per read** (the shown one and a `...Track...` one)
  over one function that takes the scope, in place of families on
  `MapReadScope` with the old name kept as a member.
- **Keyed by the diver,** not stamped: `siteMapAggregatesReadProvider`,
  `offMapDiveIdsReadProvider`, `mapDiveDaysReadProvider`,
  `siteMapCompareReadProvider`, `insightsMapViewsReadProvider`. There is no
  `SiteMapTotals`, `OffMapDives`, `MapDiveDays`, `SiteCompare` or
  `MapViews`.
- **Strings:** 46 keys, not 57.
- **Commits:** Tasks 8 and 9 are one commit, and so are 11 and 12.
- **The schema rung** is 880.

## Global Constraints

- **The map filter.** Map code reads `insightsMapFilterProvider` (or `mapScopeFilterProvider(scope)`), never `insightsFilterProvider`, and opens dives through `openMapDives`, never `openChartDives`. `test/features/insights/presentation/map/map_filter_guard_test.dart` holds it.
- **In scope** means `_diveFilter(filter, alias: 'd')` plus `AND d.diver_id = ?` when a diver is given; a site is on the map under `_siteOnMapSql('s')`. Parameters follow the SQL text; never mix positional `?` with `?1`. New repository part files join `_censusFiles` in `test/core/database/dive_stats_scope_census_test.dart`.
- **The diver.** Every new read is stamped with the diver it was read for and shown only through a `...ShownProvider` built with `mapShownFor`. Dive reads take `currentDiverIdProvider`; the views list takes `validatedCurrentDiverIdProvider`.
- Providers follow `insights_map_safety_providers.dart`: `ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter))`, `retainFor(ref, const Duration(minutes: 5))`, `await awaitInsightsFilterCaches(ref)`.
- A layer that is off watches nothing: every `ref.watch` of a layer's data lives in a widget that layer builds or in `watchFramePoints`.
- Dates are calendar days in the dives' own convention (wall clock written as UTC). A day is bucketed in SQL as `date(d.dive_date_time / 1000, 'unixepoch')`. No test depends on the machine's time zone (CI runs in Australia/Sydney).
- Units through `unitFormatterProvider`. Colours from `MapDataColors` or the theme, spacing from `Spacing`, type from the theme; no literals (`docs/developer/ui-conventions.md`).
- Strings in all 12 ARB files (ar, de, en, es, fr, he, hu, it, ja, nl, pt, zh), map keys inserted after the last `insights_map_` key in each, then `flutter gen-l10n`. Arabic plurals carry zero, one, two, few, many, other. French and Portuguese singular branches use `{count}`. A value of two or more words equal to English needs an entry in `test/l10n/kept_english_values.dart`.
- No em-dashes anywhere. No file over 800 lines; a layer past about 400 splits its card or legend into a file beside it. Tests restore any global state they set in `addTearDown`. Paths through `p.join`, temporary space through `Directory.systemTemp`.
- Run only the test files a task names, by path, each background run wrapped in `timeout 900`. Never `--build-filter`. The pre-push hook is skipped for this PR (`git push --no-verify`, the maintainer's instruction), so `dart format .` and the named tests are run before every commit.
- Commit after each task: `feat(insights): <task summary>` (Task 3 is `fix(insights): ...`). No attribution lines. Stage explicit paths. `test/_pr_shots/` is never staged.
- The branch is stacked on step 5 (`ericgriffin/adoring-germain-99429c`, PR #6414). Before the first push: `git fetch origin`, and if #6414 has merged, rebase onto `origin/main`; otherwise rebase onto its head. The schema rung (Task 10) is chosen after that fetch.

## Review Focus

1. **The active diver changes and the new site read fails.** No bubble, cell, total or chip count of the previous diver is shown; the map shows the error with Retry. (Task 3 `runDiverGuardCases` for the site totals and the off-map ids; Task 8 `a grid drawn for another diver's sites shows nothing`.)
2. **A log with a long gap, played through.** Steps with no dive draw an empty map with the readout at 0 and no empty-state card, and the camera does not move. (Task 5 `a step with no dives shows no empty-state card and keeps the camera`.)
3. **A dive at 23:30 on the last day of a step.** It belongs to that day and that step in every time zone. (Task 4 `a dive late on the last day of a month is inside that month's step`.)
4. **A saved view written by a newer build**, naming a layer or an option this build lacks, or with a `config` that is not a JSON object. Applying it sets what is known and skips the rest; renaming it leaves `config` byte for byte; a view this build cannot read at all is left out of the menu and never deleted. (Task 11 `unknown top-level keys, unknown layers and unknown options are kept in raw and skipped in the setup`, `a config that is not an object decodes to nothing`; Task 10 `rename leaves config untouched`; Task 12 `a view that cannot be read is not listed and not deleted`.)
5. **The second group equals the first, or is deleted while chosen.** The Group row never offers the first group; a deleted pick falls back to the first offered, and with none offered the legend says so and no bubble is miscolored. (Task 7 `the first group is not offered`, `a deleted pick falls back`, `with no group every bubble is the no-data colour`.)

---

### Task 0: Before screenshots

**Files:** Create (never committed, deleted in Task 13): `test/_pr_shots/insights_map_time_shots_test.dart`

- [x] **Step 1:** A throwaway golden test pumps `InsightsMapPage(embedded: true)` with `mapPageOverrides()` under the app's own theme, with Roboto and MaterialIcons loaded from the SDK, at 1400x900 and 390x844 (devicePixelRatio 2), light and dark, named by `--dart-define=STAGE=before|after`. Fixture: 40 sites with dives spread over 2012 to 2026. Two shots per size and theme: the map with the panel open, and the map with the panel closed.
- [x] **Step 2:** Run with `--update-goldens --dart-define=STAGE=before`. Copy the eight PNGs (`01-map-panel-before*`, `02-map-before*`) to the scratchpad.

---

### Task 1: Strings

**Files:**
- Modify: `lib/l10n/arb/app_*.arb` (12), generated `lib/l10n/arb/app_localizations*.dart`
- Modify (if a kept-English value is needed): `test/l10n/kept_english_values.dart`

English strings ("plural" means one and other forms on `count: int`). Reuse, do not add: `insights_chart_viewDives`, `speciesMap_card_openSite`, `insights_filterBar_allDives`, `insights_filterBar_customFilter`, `insights_map_card_dives`, `insights_map_card_labelValue`, the "None in this view" and "Not affected by the filter" keys, the Size by labels for Dives and Time underwater, `insights_map_layer_sites`, and the app's existing Cancel, Save, Rename and Delete action strings (find them by value before adding any).

| Key | English |
| --- | --- |
| `insights_map_time_show` | Show time slider |
| `insights_map_time_hide` | Hide time slider |
| `insights_map_time_narrowed` | Time range is narrowed |
| `insights_map_time_play` | Play |
| `insights_map_time_pause` | Pause |
| `insights_map_time_allTime` | All time |
| `insights_map_time_range` (from, to: String) | {from} to {to} |
| `insights_map_time_readout` (range, shown: String, plural on total) | {range} · {shown} of {count} dive / {range} · {shown} of {count} dives |
| `insights_map_time_readoutAll` (plural) | All time · {count} dive / All time · {count} dives |
| `insights_map_time_noDives` | No dives in this view |
| `insights_map_time_fromHandle` (date: String) | From {date} |
| `insights_map_time_toHandle` (date: String) | To {date} |
| `insights_map_color_compareHeading` | Compare |
| `insights_map_color_compare` | Against another group |
| `insights_map_option_group` | Group |
| `insights_map_reason_noGroup` | Save a group to compare with |
| `insights_map_size_eitherGroup` | Dives in either group |
| `insights_map_legend_sizeEither` | Size: dives in either group |
| `insights_map_compare_even` | Even |
| `insights_map_compare_mostly` (group: String) | Mostly {group} |
| `insights_map_compare_more` (group: String) | More {group} |
| `insights_map_compare_both` (plural) | {count} dive is in both groups / {count} dives are in both groups |
| `insights_map_compare_offMap` (group: String, plural) | {count} dive of {group} isn't on the map / {count} dives of {group} aren't on the map |
| `insights_map_compare_onlySites` (group: String) | Only Sites compares. Other layers show {group}. |
| `insights_map_compare_viewDives` (group: String) | View dives: {group} |
| `insights_map_compare_noGroup` | No group to compare with |
| `insights_map_layer_grid` | Grid |
| `insights_map_grid_show` | Show |
| `insights_map_grid_legend` (measure: String) | Grid: {measure} per cell |
| `insights_map_grid_followsZoom` | Cells follow the zoom |
| `insights_map_sitesCount` (plural) | {count} site / {count} sites |
| `insights_map_grid_cell` (value, sites: String) | Grid cell: {value}, {sites} |
| `insights_map_layer_areaTotals` | Area totals |
| `insights_map_area_inView` | In view |
| `insights_map_area_none` | No dives in view |
| `insights_map_area_legend` | Area totals count the sites in view. |
| `insights_map_area_timeDepth` (time, depth: String) | {time} underwater · deepest {depth} |
| `insights_map_view_label` | View |
| `insights_map_view_choose` | Choose a view |
| `insights_map_view_default` | Default |
| `insights_map_view_custom` | Custom |
| `insights_map_view_save` | Save current view… |
| `insights_map_view_manage` | Manage views… |
| `insights_map_view_saveTitle` | Save view |
| `insights_map_view_name` | Name |
| `insights_map_view_rememberPlace` | Remember where the map is looking |
| `insights_map_view_keeps` | Keeps the layers that are on, their options and the time range. |
| `insights_map_view_nameNeeded` | Enter a name |
| `insights_map_view_nameTooLong` (max: int) | Use {max} characters or fewer |
| `insights_map_view_nameInUse` | Another view has this name |
| `insights_map_view_replaceTitle` | Replace view? |
| `insights_map_view_replaceBody` (name: String) | A view named {name} already exists. Replace it? |
| `insights_map_view_replace` | Replace |
| `insights_map_view_manageTitle` | Manage views |
| `insights_map_view_deleteTitle` | Delete view? |
| `insights_map_view_deleteBody` (name: String) | Delete the view {name}? This can't be undone. |
| `insights_map_view_saveFailed` | The view could not be saved. Try again. |
| `insights_map_views_title` | Map views |

If `insights_map_sitesCount` duplicates an existing "N sites" key (step 5's group card title), reuse that key and drop this one.

- [x] **Step 1:** Add the keys to `app_en.arb` with their `@` metadata, then to the other 11 files, translated, with every plural form the language has.
- [x] **Step 2:** Run `flutter gen-l10n`. Run `flutter test test/l10n` file by file for the l10n guard files that exist there (list with `ls test/l10n`). Expected: PASS.
- [x] **Step 3:** Commit `feat(insights): strings for the map's time slider, comparison, grid, totals and views`.

---

### Task 2: The map filter

No visible change: the range provider exists and is always null here, so the map filter is the Insights filter.

**Files:**
- Create: `lib/features/insights/domain/map/map_time_range.dart`, `lib/features/insights/presentation/providers/insights_map_time_providers.dart`, `lib/features/insights/presentation/map/open_map_dives.dart`
- Modify: `lib/features/insights/presentation/open_chart_dives.dart`; every `insights_map_*_providers.dart`; `site_map_measure_providers.dart`; `map/layers/undived_layer.dart`, `chambers_layer.dart`, `wish_list_layer.dart`, `sites_legend.dart`; `pages/insights_map_page.dart`; every map file that calls `openChartDives`
- Test: `test/features/insights/domain/map/map_time_range_test.dart`, `test/features/insights/presentation/providers/insights_map_time_providers_test.dart`, `test/features/insights/presentation/map/map_filter_guard_test.dart`, `test/features/insights/presentation/map/records_layer_test.dart` (add)

**Interfaces (produces):**

```dart
// map_time_range.dart
/// Calendar days, both inclusive. Only year, month and day are read.
class MapTimeRange extends Equatable {
  const MapTimeRange(this.start, this.end);
  final DateTime start;
  final DateTime end;
}

/// [filter] with its date range cut to [range]: the later start, the
/// earlier end. Null [range] returns [filter] itself (identical).
DiveFilterState narrowFilter(DiveFilterState filter, MapTimeRange? range);

// insights_map_time_providers.dart
enum MapReadScope { shown, ruler }

/// The range the diver asked for; null is All time.
final insightsMapTimeRangeProvider = StateProvider<MapTimeRange?>((ref) => null);

/// The range the map shows. Task 2: the asked range as it is. Task 4 cuts
/// it to the track and snaps it to steps.
final mapShownTimeRangeProvider = Provider<MapTimeRange?>(...);

/// The one filter the map reads.
final insightsMapFilterProvider = Provider<DiveFilterState>(...);

/// shown: the map filter. ruler: the Insights filter without the range.
final mapScopeFilterProvider = Provider.family<DiveFilterState, MapReadScope>(...);

// open_chart_dives.dart: openChartDives gains `DiveFilterState? scope`
// (null reads insightsFilterProvider, as today).

// open_map_dives.dart
Future<void> openMapDives(BuildContext context, WidgetRef ref,
    {required String chart, required String row, required ChartDiveIdsLoader load});
// passes ref.read(insightsMapFilterProvider) as scope.

// insights_map_record_providers.dart
/// The seven records under the map filter: DiveRepository.getRecords with
/// filteredDiveRecordsProvider's ticks.
final mapDiveRecordsProvider = FutureProvider<DiveRecords>(...);
```

- [x] **Step 1: Failing domain tests** in `map_time_range_test.dart`:
  - `a null range returns the same filter`: `identical(narrowFilter(f, null), f)`.
  - `a range sets both dates on a filter with none`: start 2019-03-01, end 2019-08-31.
  - `a range is cut by the filter's own dates`: filter 2019-06-01 to 2020-12-31, range 2019-01-01 to 2019-12-31 gives 2019-06-01 to 2019-12-31.
  - `a range keeps every other axis`: a filter with `tagIds: ['t']` and a `query` keeps both.
  - `a range outside the filter's dates gives an empty span, not a wider one`: filter ends 2018-12-31, range starts 2019-01-01 gives start 2019-01-01, end 2018-12-31.
- [x] **Step 2:** Run `flutter test test/features/insights/domain/map/map_time_range_test.dart`. Expected: FAIL (no such file).
- [x] **Step 3:** Implement `MapTimeRange` and `narrowFilter`. Run again. Expected: PASS.
- [x] **Step 4: Failing provider tests** in `insights_map_time_providers_test.dart`:
  - `with no range the map filter is the Insights filter`: `identical` to `insightsFilterProvider`'s value.
  - `a range narrows the shown scope and leaves the ruler scope alone`.
  - `the Insights filter is untouched by a range`.
- [x] **Step 5:** Implement the providers. Run. Expected: PASS.
- [x] **Step 6: Failing guard test** `map_filter_guard_test.dart`. It reads source files with `dart:io` (paths through `p.join`):
  - Scanned: every `.dart` under `lib/features/insights/presentation/map/`, `lib/features/insights/presentation/providers/insights_map_*_providers.dart`, `site_map_measure_providers.dart`, `pages/insights_map_page.dart`.
  - `no map file names insightsFilterProvider or openChartDives`, outside `_allowed`: a `Map<String, String>` of path to reason, holding `insights_map_time_providers.dart` ("builds the map filter"), `insights_map_page.dart` ("refits when the Insights filter changes"; the test also asserts the page names it only inside `ref.listen(`), `open_map_dives.dart` ("the map's one tap-through").
  - `no map file watches an outside provider that reads the Insights filter`: the test collects every top-level `final <name>Provider =` in `lib/features/insights/presentation/providers/*.dart` outside the scanned set whose declaration body (to the next top-level declaration) contains `insightsFilterProvider` or `_keepAliveWithExpiry(ref)`, and fails when a scanned file names one. `_allowedOutside` holds `awaitInsightsFilterCaches` is a function and is not collected; add `filteredDiveRecordsProvider` to neither list, so the Records layer must stop using it.
  - `the guard can fail`: the same check run on an in-memory string naming `insightsFilterProvider` reports it.
- [x] **Step 7:** Run it. Expected: FAIL, listing the 27 watches, the four layer files, the page, the `openChartDives` callers and `filteredDiveRecordsProvider`.
- [x] **Step 8:** Convert. In every listed provider, `ref.watch(insightsFilterProvider)` becomes `ref.watch(insightsMapFilterProvider)`; `watchInsightsChanges(filter:)` takes the same value; `awaitInsightsFilterCaches(ref)` stays. The four layer files and the page's chip, empty state and retry read the map filter; the page's `ref.listen(insightsFilterProvider, ...)` stays. Every map `openChartDives(` becomes `openMapDives(`. `mapRecordEntriesProvider` reads `mapDiveRecordsProvider`.
  **Pickers' lists stay on the whole track:** `siteMapGearItemsProvider`, `siteMapCustomFieldKeysProvider`, the buddies list the picker offers and the species list the picker offers read `mapScopeFilterProvider(MapReadScope.ruler)`, and `siteMapCurrenciesProvider` is worked out from ruler reads. Where the list and the drawn values come from one read today (buddies, sightings), split it into a family on `MapReadScope` and keep the old name as the `shown` member, so existing overrides still compile; the picker resolves against the ruler member.
- [x] **Step 9: Records test** (add to `records_layer_test.dart`): `the seven records follow the map filter`: with dives in 2019 and 2023 and a range of 2019, the deepest flag is 2019's deepest dive; with no range it equals `filteredDiveRecordsProvider`'s.
- [x] **Step 10:** Run the guard test, the two new test files, `records_layer_test.dart`, and each existing test file under `test/features/insights/presentation/map/`, `.../providers/insights_map_*` and `.../pages/insights_map_page*_test.dart`, one path per run. Expected: PASS.
- [x] **Step 11:** `dart format .`, then commit `feat(insights): one map filter that every map read takes`.

---

### Task 3: Tie the site totals to their diver

**Files:**
- Modify: `lib/features/insights/domain/map/site_map_values.dart` (add `SiteMapTotals`), `providers/insights_map_providers.dart`, `site_map_measure_providers.dart`, `pages/insights_map_page.dart`
- Test: `test/features/insights/presentation/providers/insights_map_providers_test.dart`, `test/features/insights/presentation/pages/insights_map_page_fixtures.dart`, every test file that overrides `siteMapAggregatesProvider` or `offMapDiveIdsProvider`

**Interfaces (produces):**

```dart
class SiteMapTotals extends Equatable {
  const SiteMapTotals({required this.diverId, required this.sites});
  final String? diverId;
  final List<SiteMapAggregate> sites;
}
class OffMapDives extends Equatable {
  const OffMapDives({required this.diverId, required this.ids});
  final String? diverId;
  final List<String> ids;
}

/// Raw and stamped. Show siteMapAggregatesProvider, never this.
final siteMapTotalsFamily = FutureProvider.family<SiteMapTotals, MapReadScope>(...);
final offMapDivesRawProvider = FutureProvider<OffMapDives>(...);

/// For the active diver only (mapShownFor).
final siteMapAggregatesFamily =
    Provider.family<AsyncValue<List<SiteMapAggregate>>, MapReadScope>(...);
final siteMapAggregatesProvider = siteMapAggregatesFamily(MapReadScope.shown);
final offMapDiveIdsProvider = Provider<AsyncValue<List<String>>>(...);

// test fixtures (insights_map_page_fixtures.dart)
Override siteTotalsOverride(
    FutureOr<List<SiteMapAggregate>> Function(Ref ref) read);   // every scope, stamped with the current diver
Override offMapOverride(FutureOr<List<String>> Function(Ref ref) read);
```

- [x] **Step 1: Failing tests.** In `insights_map_providers_test.dart` add `runDiverGuardCases` for `(siteMapTotalsFamily(MapReadScope.shown), siteMapAggregatesFamily(MapReadScope.shown) mapped to SiteMapTotals)` and for the off-map pair. (`runDiverGuardCases` takes a `Provider<AsyncValue<T>>` of the stamped type: add a private shown provider of `SiteMapTotals` for the test's use, or widen the helper with a `shownAs` mapper; pick whichever keeps the helper's three cases unchanged.)
- [x] **Step 2:** Run. Expected: FAIL (`siteMapTotalsFamily` undefined).
- [x] **Step 3:** Implement. Readers of `.future` (`siteMapCurrenciesProvider`) await `siteMapTotalsFamily(scope).future`; the page invalidates `siteMapTotalsFamily` and `offMapDivesRawProvider` on Retry.
- [x] **Step 4:** Replace every test override of the two providers with `siteTotalsOverride` and `offMapOverride`.
- [x] **Step 5:** Run the provider test and each touched test file by path. Expected: PASS.
- [x] **Step 6:** `dart format .`, commit `fix(insights): show the map's site totals only to the diver they were read for`.

---

### Task 4: The time track (domain and read)

**Files:**
- Create: `lib/features/insights/data/repositories/insights_repository_map_time.dart` (part of `insights_repository.dart`; add the `part` line and the census entry)
- Modify: `map_time_range.dart`, `insights_map_time_providers.dart`
- Test: `map_time_range_test.dart`, `test/features/insights/data/repositories/insights_repository_map_time_test.dart`, `insights_map_time_providers_test.dart`

**Interfaces (produces):**

```dart
// map_time_range.dart
class MapDiveDay extends Equatable {
  const MapDiveDay(this.day, this.dives, this.onMap);
  final DateTime day;   // UTC midnight of the dive's wall clock day
  final int dives;
  final int onMap;
}
class MapDiveDays extends Equatable {   // stamped
  const MapDiveDays({required this.diverId, required this.days});
  final String? diverId;
  final List<MapDiveDay> days;   // ascending
}
enum MapTimeStepSize { day, month, quarter, year }
const int kMapTimeMaxSteps = 150;

class MapTimeTrack extends Equatable {
  /// Empty when [days] is empty.
  factory MapTimeTrack.of(List<MapDiveDay> days);
  final MapTimeStepSize stepSize;
  final List<DateTime> stepStarts;   // first day of each step, ascending
  final List<int> stepDives;         // dives per step, same length
  final int totalDives;
  DateTime get firstDay;             // first day of the first step
  DateTime get lastDay;              // last day of the last step
  int get stepCount;
  DateTime stepEnd(int index);       // last day of step [index]
  /// The steps [range] covers after cutting it to the track, or null when
  /// it covers every step or lies wholly outside the track.
  ({int first, int last})? stepsOf(MapTimeRange? range);
  /// The range of steps first..last inclusive, or null for the whole track.
  MapTimeRange? rangeOf(int first, int last);
  int divesIn(int first, int last);
}

// insights_repository_map_time.dart
Future<List<MapDiveDay>> getMapDiveDayCounts(
    {String? diverId, DiveFilterState filter = const DiveFilterState()});

// insights_map_time_providers.dart
final mapDiveDaysProvider = FutureProvider<MapDiveDays>(...);        // under mapScopeFilterProvider(ruler)
final mapDiveDaysShownProvider = Provider<AsyncValue<MapDiveDays>>(...);
final mapTimeTrackProvider = Provider<AsyncValue<MapTimeTrack>>(...);
// mapShownTimeRangeProvider now: the asked range cut and snapped through
// track.rangeOf(track.stepsOf(asked)); the asked range as it is while the
// track loads.
```

- [x] **Step 1: Failing domain tests** (`MapTimeTrack`):
  - `no days is an empty track`; `one day is one step, by day`.
  - `three weeks step by day`: 2024-03-01 to 2024-03-21 gives 21 steps.
  - `two years step by month`: 2023-01-15 to 2024-12-20 gives 24 steps, first step starts 2023-01-01, last ends 2024-12-31.
  - `thirty years step by quarter`: 1996-02-10 to 2026-01-05 gives 120 steps, `MapTimeStepSize.quarter`.
  - `the step size is the finest that gives at most 150 steps`: 151 days gives months.
  - `a dive late on the last day of a month is inside that month's step`: day 2024-01-31 counts in the step starting 2024-01-01.
  - `stepsOf a range wholly inside`; `stepsOf the whole track is null`; `stepsOf a range outside the track is null`; `stepsOf snaps a mid-month range outward to whole steps`.
  - `rangeOf the whole track is null`; `rangeOf(1, 1)` is that step's first to last day.
  - `divesIn adds the steps`.
- [x] **Step 2:** Run. Expected: FAIL. Implement. Run. Expected: PASS.
- [x] **Step 3: Failing repository tests** (in-memory database, `MapTestSeed`):
  - `one row per day with a dive, ascending`.
  - `counts follow the diver, the filter and the statistics scope` (a planned dive and an excluded dive add nothing).
  - `a dive with no site, or a site off the map, counts in dives and not in onMap`.
  - `a dive at 23:30 and one at 00:10 the next day are two days`.
  - `15,000 dives read in under a second` (in the existing scale-test style for step 4's reads).
- [x] **Step 4:** Run. Expected: FAIL. Implement the read (one `GROUP BY` on the day expression, with `SUM(CASE WHEN <site on map> THEN 1 ELSE 0 END)` over a `LEFT JOIN dive_sites`). Run. Expected: PASS. Run `test/core/database/dive_stats_scope_census_test.dart`. Expected: PASS.
- [x] **Step 5: Provider tests:** `runDiverGuardCases` for the day counts (map `sitesOf` to the set of day strings); `the shown range snaps to the track`; `a range outside the track shows as All time and stays asked`; `a new dive keeps the asked range and snaps it to the new steps`.
- [x] **Step 6:** Implement, run, expected PASS. `dart format .`, commit `feat(insights): the map's time track and its day counts`.

---

### Task 5: The time strip

**Files:**
- Create: `lib/features/insights/presentation/map/time/map_time_strip.dart`, `map_time_bars.dart`, `map_time_player.dart`
- Modify: `pages/insights_map_page.dart`, `insights_map_time_providers.dart`
- Test: `test/features/insights/presentation/map/time/map_time_strip_test.dart`, `test/features/insights/presentation/pages/insights_map_page_time_test.dart`

**Interfaces (produces):**

```dart
final insightsMapTimeStripOpenProvider = StateProvider<bool>((ref) => false);

/// The strip: Play, readout, All time, bars, range slider, end dates.
class MapTimeStrip extends ConsumerStatefulWidget { const MapTimeStrip({super.key}); }

/// Advances the asked range one step at a time. Pure of widgets.
class MapTimePlayer {
  MapTimePlayer({required this.read, required this.write, required this.sitesSettled});
  bool get playing;
  void start();   // build-up when the range starts at step 0, else slide
  void stop();
}
const Duration kMapTimePlayFloor = Duration(milliseconds: 700);
const Duration kMapTimeDragPause = Duration(milliseconds: 200);

/// A step's date as the readout, the handles and the track's ends write
/// it: the year alone for year steps, month and year (`DateFormat.yMMM`)
/// for month and quarter steps, the full date (`DateFormat.yMMMd`) for day
/// steps, in the app's locale.
String mapTimeLabel(DateTime day, MapTimeStepSize size, String locale);
```

Keys: `insights_map_time_button`, `insights_map_time_strip`, `insights_map_time_play`, `insights_map_time_allTime`, `insights_map_time_slider`, `insights_map_time_readout`, `insights_map_time_bars`.

- [x] **Step 1: Failing strip tests** (pump `MapTimeStrip` alone with `mapDiveDaysProvider` overridden):
  - `shows All time and the total with no range`.
  - `labels follow the step size`: `mapTimeLabel` gives `2019` for a year step, `Mar 2019` for a month step and `Mar 4, 2019` for a day step in `en`.
  - `dragging the right handle shows the pending range at once and sets the range after the pause`: after the gesture the readout changes immediately; `insightsMapTimeRangeProvider` changes only after `kMapTimeDragPause`.
  - `bars inside the range take the primary colour`.
  - `All time clears the range`.
  - `one step disables the slider and Play`; `no dives shows insights_map_time_noDives`.
  - `each handle is labelled with its date` (semantics).
  - `Play with the left handle at the start builds up from the first step`; `Play with the left handle moved slides the window at its length`; `Play at the end starts over`; `Play stops at the end, on a drag, on All time and on dispose`.
  - `a step waits for the sites read`: with a sites read that completes after 2 s, the next step does not come at 700 ms.
  - `at twice the text size nothing overflows at 360 px`; `right to left mirrors the handles`.
- [x] **Step 2:** Run. Expected: FAIL. Implement the three files (the platform `RangeSlider` with `divisions: stepCount - 1`). Run. Expected: PASS.
- [x] **Step 3: Failing page tests** (`insights_map_page_time_test.dart`):
  - `the clock button opens and closes the strip`, `and shows a dot while narrowed and closed`.
  - `closing the strip keeps the range`.
  - `on a narrow page opening the strip closes the bottom panel, and opening the panel closes the strip`; `on a wide page both are open`.
  - `the legend and an open card sit above the strip`.
  - `narrowing re-reads the sites and the chip under the range` (the readout's dives equal the Sites total plus the chip's count).
  - `a step with no dives shows no empty-state card and keeps the camera`.
  - `narrowing does not clear an open card whose site is still drawn`.
  - `a change of the Insights filter or of the diver resets the range and stops Play`.
  - `chambers, wish list and sites not dived say Not affected by the filter while narrowed`.
  - `on a map under kLowMapHeight the strip has no bars`.
- [x] **Step 4:** Run. Expected: FAIL. Wire the page: `moreButton` for the clock, the strip under the map stack, `bottomInset` grown by the strip's height, the empty state gated on `mapShownTimeRangeProvider == null`, the reset listeners. Run. Expected: PASS.
- [x] **Step 5:** `dart format .`, commit `feat(insights): a time slider under the map`.

---

### Task 6: The ruler holds still

**Files:**
- Modify: `site_map_measure_providers.dart`, `insights_map_providers.dart`, `map/layers/site_map_paint.dart`, `sites_legend.dart`
- Test: `test/features/insights/presentation/map/site_map_paint_test.dart` (create if absent), `sites_layer_test.dart`, `insights_map_page_time_test.dart`

**Interfaces (produces):**

```dart
// Each read a Sites choice needs becomes a family on MapReadScope, with its
// old name kept as the shown member:
//   siteMapSpeciesFamily, siteMapMoneyByCurrencyFamily, siteMapGearDivesFamily,
//   siteMapCategoryCountsFamily((SiteMapCategory, MapReadScope)),
//   siteMapSitesFamily
// siteMapYearChangeProvider is not split: it ignores the range already.

/// The sites the ruler is measured from: the shown sites with no range,
/// else the ruler scope's.
final siteMapRulerSitesProvider = Provider<AsyncValue<List<SiteMapAggregate>>>(...);
final siteMapRulerCountsProvider =
    Provider.family<AsyncValue<Map<String, Map<String, int>>>, SiteMapCategory>(...);

// site_map_paint.dart
factory SiteMapPaint.of(
  List<SiteMapAggregate> sites,
  SiteMapSizeBy sizeBy,
  SiteMapColorBy colorBy,
  Map<String, Map<String, int>> counts, {
  List<SiteMapAggregate>? rulerSites,               // null: sites
  Map<String, Map<String, int>>? rulerCounts,       // null: counts
});
// maxSize, minSize, breaks, split, measureMin/Max, ranked, legendKeys,
// hasOther and hasNoData come from the ruler; `counts` stays the shown
// sites' counts.
```

- [x] **Step 1: Failing paint tests:**
  - `with a ruler the radius is measured against the ruler's largest site`: shown site of 3 dives, ruler largest 60 gives `bubbleRadius(3, 60)`.
  - `a measure's class comes from the ruler's breaks`.
  - `category colours rank by the ruler's counts, and a site's key by its own shown counts`.
  - `with no ruler the paint is as before` (the existing expectations).
- [x] **Step 2:** Run. Expected: FAIL. Implement. Run. Expected: PASS.
- [x] **Step 3: Failing provider and page tests:**
  - `with no range the ruler makes no second read` (a counting override of `siteMapTotalsFamily` sees one call, scope shown).
  - `with a range the ruler reads once and not again when the range moves`.
  - `the Sites legend does not change when the range moves`.
  - `a bubble grows as the range widens` (radius at 2012 to 2014 is smaller than at All time for the same site).
- [x] **Step 4:** Implement the families and `siteMapPaintProvider`'s ruler inputs. Run the paint test, `sites_layer_test.dart`, `sites_options_test.dart`, the page time test. Expected: PASS.
- [x] **Step 5:** `dart format .`, commit `feat(insights): sizes and colour classes hold still while the time range is narrowed`.

---

### Task 7: Compare two groups

**Files:**
- Create: `lib/features/insights/domain/map/map_compare.dart`, `lib/features/insights/presentation/providers/insights_map_compare_providers.dart`, `lib/features/insights/presentation/map/layers/sites_compare_parts.dart` (legend notes and card rows)
- Modify: `insights_repository_map_time.dart` (add the read), `site_map_options.dart`, `site_map_values.dart`, `site_map_measure_providers.dart`, `site_map_paint.dart`, `sites_options.dart`, `sites_option_rows.dart`, `sites_legend.dart`, `site_map_card.dart`, `sites_layer.dart` (frame points)
- Test: `test/features/insights/domain/map/map_compare_test.dart`, `insights_repository_map_time_test.dart`, `test/features/insights/presentation/providers/insights_map_compare_providers_test.dart`, `sites_options_test.dart`, `sites_layer_test.dart`

**Interfaces (produces):**

```dart
// map_compare.dart
class SiteCompareCounts extends Equatable {
  const SiteCompareCounts(this.first, this.second, this.both);
  final int first, second, both;
  int get either => first + second - both;
  /// (second - first) / (first + second); null when both are 0.
  double? get balance;
  SiteCompareCounts operator +(SiteCompareCounts other);
}
const List<double> kCompareBreaks = [-0.6, -0.2, 0.2, 0.6];
/// 0 mostly first .. 2 even .. 4 mostly second. A break belongs to the
/// class toward even: -0.6 is class 1, 0.6 is class 3.
int compareClass(double balance);
class SiteCompareRow extends Equatable {   // one site of the union
  final String siteId, name; final double latitude, longitude; final SiteCompareCounts counts;
}
class SiteCompare extends Equatable { final String? diverId; final List<SiteCompareRow> rows; }  // stamped

// site_map_options.dart
final class SiteMapColorCompare extends SiteMapColorBy { const SiteMapColorCompare(); }
// site_map_values.dart: SiteMapValues gains `final SiteCompareCounts? compare`
// (combine adds; copyWith; props).

// insights_repository_map_time.dart
Future<List<SiteCompareRow>> getSiteMapCompare({
  String? diverId, required DiveFilterState first, required DiveFilterState second});

// insights_map_compare_providers.dart
const String kMapCompareAllDives = 'all';
typedef MapCompareGroup = ({String id, String name, DiveFilterState filter});
final siteMapCompareGroupChoiceProvider = StateProvider<String?>((ref) => null);
final mapFirstGroupNameProvider = Provider<AsyncValue<String>>(...);      // group name, All dives, or Custom filter
final siteMapCompareGroupsProvider = Provider<AsyncValue<List<MapCompareGroup>>>(...);  // offered, without the first group
final siteMapCompareGroupProvider = Provider<AsyncValue<MapCompareGroup?>>(...);        // the pick, else the first offered
final siteMapCompareFamily = FutureProvider.family<SiteCompare?, MapReadScope>(...);    // null with no group
final siteMapCompareShownFamily = Provider.family<AsyncValue<SiteCompare?>, MapReadScope>(...);
final siteMapCompareOffMapProvider = FutureProvider<int>(...);
```

The second group's filter under a scope is `narrowFilter(group.filter, range)` for shown and `group.filter` for ruler. Its reads wait on `awaitQueryCachesIfRead(ref, diveFilterTablesTouched(second))` and tick on `repository.watchInsightsChanges(filter: second)` and on saved queries.

- [x] **Step 1: Failing domain tests:**
  - `either leaves out dives counted twice`: `(5, 4, 2).either == 7`.
  - `balance`: `(3, 1, 0)` is -0.5; `(0, 4, 0)` is 1; `(0, 0, 0)` is null.
  - `classes at each break`: -1 is 0, -0.6 is 1, -0.2 is 2, 0 is 2, 0.2 is 2, 0.6 is 3, 0.61 is 4.
  - `merging adds the three counts and the class is worked out again`.
- [x] **Step 2:** Run, FAIL, implement, PASS.
- [x] **Step 3: Failing repository tests:**
  - `a site only the second group has dived is returned with first 0`.
  - `a dive in both groups counts in first, second and both`.
  - `a planned dive, an excluded dive and a site with a bad position are left out`.
  - `with the first filter empty, first counts every dive in scope`.
  - `the diver clause applies to both groups`.
  - `15,000 dives read in under a second`.
- [x] **Step 4:** Run, FAIL. Implement: one select over `dives d JOIN dive_sites s` with `SUM(CASE WHEN d.id IN (<first>) ...)`, the three counts, and `WHERE ... AND (inFirst OR inSecond)`, where an empty view filter stands for every dive. Bind parameters in text order. PASS. Census test PASS.
- [x] **Step 5: Failing provider tests:**
  - `the first group is not offered` (the active saved group; All dives when the filter is empty).
  - `a deleted pick falls back to the first offered`; `with none offered the group is null`.
  - `only applicable groups are offered`.
  - `runDiverGuardCases` for the compare pair.
  - `while comparing the site list is the union`, with a second-only site carrying `diveCount 0` and its `compare` counts.
  - `the second group is narrowed by the range and not by the Insights filter`.
- [x] **Step 6:** Implement the providers and `siteMapSitesFamily`'s union (first group's sites with `compare` set, then second-only sites in the read's order).
- [x] **Step 7: Failing paint, options, legend and card tests:**
  - `while comparing, size is either, measured against the ruler's largest either`.
  - `colour is MapDataColors.diverging[compareClass(balance)]`; `with no group every bubble is the no-data colour`.
  - `Color by lists Compare with one entry`; `it is disabled with insights_map_reason_noGroup when nothing is offered`; `choosing it shows the Group row and disables Size by reading Dives in either group`; `leaving it restores Size by`.
  - `the legend names the first group at the purple end and the second at the orange end`; `the three notes appear only when they apply`.
  - `a site's card gives each group's dives and one View dives per group`; `a group with no dive there has no action`; each action opens that group's dives at the site through `openMapDives` with `getSiteMapDiveIds` under that group's shown filter.
  - `fit-all frames the union while comparing`.
  - In `site_anchored_layer_test.dart`: `while comparing, rings still merge with the bubbles and a second-only site has none`.
  - `a long group name is cut in the Group row and in the legend at 360 px`.
- [x] **Step 8:** Implement. Run every test file this task names. Expected: PASS.
- [x] **Step 9:** `dart format .`, commit `feat(insights): colour sites by which of two groups leads`.

---

### Task 8: Grid layer

**Files:**
- Create: `lib/features/insights/domain/map/map_grid.dart`, `lib/features/insights/presentation/map/layers/grid_layer.dart`, `grid_layer_parts.dart` (legend and card), `lib/features/insights/presentation/providers/insights_map_grid_providers.dart`
- Modify: `insights_map_catalogue.dart` (after `DensityLayer()`), `insights_map_catalogue_test.dart` (panel order: Sites, Dive density, Grid, Area totals, Journey lines, ...; Area totals joins in Task 9)
- Test: `test/features/insights/domain/map/map_grid_test.dart`, `test/features/insights/presentation/map/grid_layer_test.dart`

**Interfaces (produces):**

```dart
// map_grid.dart
typedef GridCellKey = ({int z, int x, int y});
String gridCellId(GridCellKey key);            // 'z/x/y'
GridCellKey? parseGridCellId(String id);
/// Two tile levels finer than the zoom: (zoom.floor() + 2), at least 0.
int gridLevelForZoom(double zoom);
/// The tile [lat], [lon] falls in at [level]. Latitude is clamped to the
/// tile grid (about 85.05 degrees), longitude wrapped to -180..180.
GridCellKey gridCellOf(double lat, double lon, int level);
({double west, double south, double east, double north}) gridCellBounds(GridCellKey key);
class GridCell extends Equatable {
  final GridCellKey key; final List<String> siteIds; final SiteMapValues values;
}
/// Cells with at least one dive, by key.
Map<GridCellKey, GridCell> binSites(List<SiteMapAggregate> sites, int level);
enum MapGridShow { dives, time, sites }
double gridValue(GridCell cell, MapGridShow show);

// insights_map_grid_providers.dart
final mapGridShowProvider = StateProvider<MapGridShow>((ref) => MapGridShow.dives);
final mapGridLevelProvider = StateProvider<int?>((ref) => null);   // reported by the layer's map widget
final mapGridCellsFamily = Provider.family<AsyncValue<Map<GridCellKey, GridCell>>, MapReadScope>(...);
final mapGridBreaksProvider = Provider<AsyncValue<List<double>>>(...);  // quantileBreaks over the ruler's cells
```

Layer: id `grid`, `InsightsMapLayerGroup.yourDives`, off by default, draw order 16. Fill opacity 0.78 (as `kMapGridFillOpacity`). Keys: `insights_map_grid_cell_<z/x/y>`, `insights_map_grid_show`.

- [x] **Step 1: Failing domain tests:**
  - `level`: zoom 3.0 gives 5, 3.9 gives 5, 4.0 gives 6, -1 gives 0.
  - `cell of (0, 0) at level 1 is x 1, y 1`; `(85.5, 10)` and `(89.9, 10)` fall in row 0; `(-89, 10)` in the last row; `longitude 180 and -180 are the same column`.
  - `bounds of a cell contain its own points and not its neighbour's`; a cell at the east edge ends at 180.
  - `binning adds each cell's sites by SiteMapValues.combine`, and the cells' dives add up to the sites' dives.
  - `a site with no dives adds no cell` (a second-only compare site).
  - `ids round-trip`; `a malformed id parses to null`.
- [x] **Step 2:** Run, FAIL, implement, PASS.
- [x] **Step 3: Failing layer tests** (`pumpMapLayer(tester, const GridLayer(), ...)`):
  - `draws one cell per occupied tile at zoom 11 and fewer at zoom 6`.
  - `a cell shows its figure in short form (12K)` and `hides it when the cell is too small at 2x text`.
  - `Show switches the figure to time and to sites`.
  - `shading uses the ruler's classes`: under a range the class of a cell follows breaks worked out from the whole track's cells.
  - `a tap anywhere in a cell opens its card`: title is the site's name for one site and `insights_map_sitesCount` otherwise; facts are dives, sites and time underwater; View dives calls `getMapSitesDiveIds` with the cell's site ids through `openMapDives`.
  - `the selected cell is outlined in the primary colour`.
  - `a level change closes the card` (`ClearMapSelection`).
  - `a cell across the date line is drawn in the world copy in view`.
  - `the legend gives the measure, its boundaries in the diver's units and Cells follow the zoom`; `with no dive it says None in this view, and so does the row under the switch`.
  - `each cell is a button labelled insights_map_grid_cell`.
  - `a grid drawn for another diver's sites shows nothing` (through the guarded site totals).
  - `2,000 sites bin and draw at zoom 2 and zoom 12`.
- [x] **Step 4:** Implement. The map widget reports `gridLevelForZoom(camera.zoom)` to `mapGridLevelProvider` after the frame, and recomputes cells only when the level or the data changes. Run. Expected: PASS. Run the catalogue test. Expected: PASS.
- [x] **Step 5:** `dart format .`, commit `feat(insights): a grid layer of dives per cell`.

---

### Task 9: Area totals layer

**Files:**
- Create: `lib/features/insights/domain/map/map_area_totals.dart`, `lib/features/insights/presentation/map/layers/area_totals_layer.dart`
- Modify: `insights_map_frame.dart`, `pages/insights_map_page.dart`, `insights_map_catalogue.dart` (after `GridLayer()`), `map_layer_harness.dart`
- Test: `test/features/insights/domain/map/map_area_totals_test.dart`, `test/features/insights/presentation/map/area_totals_layer_test.dart`, `insights_map_page_time_test.dart`

**Interfaces (produces):**

```dart
// map_area_totals.dart
/// Whether a point drawn at [offset] on a map of [size] is visible, given
/// the height [coveredBottom] a panel or the strip covers.
bool isInView(Offset offset, Size size, {double coveredBottom = 0});
class AreaTotals extends Equatable {
  final List<String> siteIds; final SiteMapValues values;   // combine of the sites in view
  int get sites;
}
AreaTotals areaTotalsOf(Iterable<SiteMapAggregate> inView);

// insights_map_frame.dart: InsightsMapFrame gains
//   final double Function() coveredBottom;   // read when called, as zoomToBounds is
```

Layer: id `areaTotals`, `InsightsMapLayerGroup.yourDives`, off by default, draw order 90 (its box is above every mark), no frame points. The box is a map child aligned top start, below the off-map chip's row (`Spacing.s16 + 48 + Spacing.s8` from the top) and ending short of the corner controls. It recounts on `MapEventMoveEnd`, `MapEventRotateEnd` and `MapEventFlingAnimationEnd`, and at most every 150 ms while the map moves. A site is in view when `isInView` holds for its screen offset in any of `worldCopyCameras(camera)`.

- [x] **Step 1: Failing domain tests:** `a point inside is in view`; `a point under the covered band is not`; `a point on the edge is in view`; `totals combine the sites and count them`; `no site gives zero dives`.
- [x] **Step 2:** Run, FAIL, implement, PASS.
- [x] **Step 3: Failing layer tests:**
  - `with every site in view the box equals the Sites totals`.
  - `panning a site out of view removes its dives`.
  - `a site under the bottom panel is left out` (`coveredBottom` 200).
  - `a site visible in a neighbouring world copy counts`; `a rotated map counts what is on screen`.
  - `the box shows dives, sites, time underwater and the deepest dive in the diver's units` (imperial settings give feet).
  - `View dives opens exactly the dives of the sites in view`.
  - `it says insights_map_area_none with no site in view`, `shows a progress line while the sites load`, `shows the off-map sentence when the chip's count is not zero`, and `shows the error with Retry on a failed read`.
  - `the legend is one line`.
  - `at 360 px and 2x text the box does not overlap the corner controls`.
- [x] **Step 4:** Implement; the page passes `coveredBottom: () => _bottomInset` to `InsightsMapFrame`. Run the layer test, the catalogue test and the page time test. Expected: PASS.
- [x] **Step 5:** `dart format .`, commit `feat(insights): area totals for the sites in view`.

---

### Task 10: The saved views table

**Files:**
- Create: `lib/core/database/tables/insights_map_view_tables.dart`, `lib/core/database/migrations/helpers/insights_map_view_migrations.dart`, `lib/features/insights/data/repositories/insights_map_view_repository.dart`
- Modify (each where `chart_presets` is, the new entry directly after it): `lib/core/database/database.dart` (import, export, `tables:`, `currentSchemaVersion`, `migrationVersions`), `migrations/app_database_migrations.dart` (`part`), `migrations/ladder/rungs_v454_onward.dart` (or the newest rung file after the rebase), `migrations/before_open_table_backstops.dart`, `lib/core/database/change_log/change_log_policy.dart`, `lib/core/services/sync/sync_data_serializer.dart`, `lib/core/services/sync/sync_service.dart`, `lib/core/data/repositories/sync_repository.dart`, `lib/features/change_log/presentation/change_log_labels.dart`, `tool/demo_data/src/checks/coverage_check.dart`, `test/architecture/agent_write_coverage_exempt.dart`
- Test: `test/core/database/migration_v<rung>_insights_map_views_test.dart`, `test/core/services/sync/insights_map_views_sync_round_trip_test.dart`, `test/features/insights/data/repositories/insights_map_view_repository_test.dart`; add entries to `test/core/services/sync/sync_parent_refs_completeness_test.dart`, `sync_data_serializer_batch_coverage_test.dart`, `test/features/agent_access/data/records/record_catalog_guard_test.dart`, `test/features/change_log/presentation/change_log_labels_test.dart`, `test/architecture/repository_tick_stream_test.dart`

**Interfaces (produces):**

```dart
// insights_map_view_tables.dart
@DataClassName('InsightsMapViewRow')
class InsightsMapViews extends Table {
  TextColumn get id => text()();
  TextColumn get diverId =>
      text().references(Divers, #id, onDelete: KeyAction.cascade)();
  TextColumn get name => text()();
  TextColumn get config => text()();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  TextColumn get hlc => text().nullable()();
  @override
  Set<Column> get primaryKey => {id};
}
// No index: a diver has a handful of views.

// insights_map_view_migrations.dart (part of app_database_migrations.dart)
// extension InsightsMapViewMigrations on AppDatabase:
//   Future<void> _assertInsightsMapViewSchema()   // returns early without a divers table; creates the table when missing

// insights_map_view_repository.dart
class InsightsMapViewRepository {
  static const String entity = 'insightsMapViews';
  Stream<void> watchInsightsMapViewsChanges();
  Future<List<InsightsMapViewRow>> getAll(String diverId);          // by name, ignoring case
  Future<String> create({required String diverId, required String name, required String config});
  Future<void> replaceConfig(String id, String config);
  Future<void> rename(String id, String name);                      // writes name and updatedAt only
  Future<void> delete(String id);
}
final insightsMapViewRepositoryProvider = Provider<InsightsMapViewRepository>(...);
```

Sync entity `insightsMapViews`, table `insights_map_views`, an ordinary entity with its own clock (`hasUpdatedAt: true`), placed directly after `chartPresets` in every list so `_baseTables` keeps the order of `SyncData.toJson`. It is not parent-gated, not clock-guarded, and has no parent refs. Writes mark the row pending through `SyncRepository.markRecordPending(entityType: InsightsMapViewRepository.entity, ...)` and a delete logs a deletion, exactly as `ChartPresetRepository` does.

**Registration checklist** (each is one entry shaped like the `chartPresets` one beside it):

1. `database.dart`: import, export, `InsightsMapViews,` in `tables:`, `<rung>,` appended to `migrationVersions`, `currentSchemaVersion = <rung>`. `minimumCompatibleSchemaVersion` does not move.
2. `app_database_migrations.dart`: `part 'helpers/insights_map_view_migrations.dart';`
3. Rung: `if (from < <rung>) await _assertInsightsMapViewSchema();` and `if (from < <rung>) await reportProgress();`, with a comment naming issue #6431.
4. `before_open_table_backstops.dart`: `await _assertInsightsMapViewSchema();`
5. `change_log_policy.dart`: `'insights_map_views': ChangeLogClass.tracked,`
6. `sync_data_serializer.dart`, fourteen places: the `SyncData` field, constructor default, `toJson`, `fromJson`, `_baseTables`, `_buildSyncDataUnmemoised` with a new `_exportInsightsMapViews(hlcSince)`, `fetchRecord`, `fetchRecords`, `_upsertRecordApply`, `_upsertRecordsApply`, `recordIdsFor`, `_syncTableFor`, `_deleteRecordApply`.
7. `sync_service.dart`: the merge-order entry `(type: 'insightsMapViews', records: data.insightsMapViews, hasUpdatedAt: true)` and `'insightsMapViews': true` in `entityHasUpdatedAt`.
8. `sync_repository.dart`: `'insightsMapViews': (table: 'insights_map_views', pk: 'id'),` in `hlcTargets`.
9. `change_log_labels.dart`: `'insights_map_views' => l.insights_map_views_title,` (the string is Task 1's). `change_log_labels_test.dart` asserts the English and the German label.
10. Conflict catalogue: nothing to add. `name` and `config` are shared keys already; adding either again trips the catalogue's assert.
11. Agent access: `'insights_map_views',` in `_unexposedTables` of `record_catalog_guard_test.dart` ("a saved arrangement of the Insights map: screen state"), and `'lib/features/insights/data/repositories/insights_map_view_repository.dart:*'` in `agent_write_coverage_exempt.dart` with the same reason.
12. Demo data: `'insights_map_views'` in `demoCoverageExclusions` ("a diver's own map setups; the demo opens on the default view, as a new logbook does").
13. `sync_parent_refs_completeness_test.dart`: `'insights_map_views': 'insightsMapViews',` in `syncedTables`. `sync_data_serializer_batch_coverage_test.dart`: the `targets` entry.
14. `repository_tick_stream_test.dart`: the tick-map entry and a group that inserts a diver, then a view, and sees the tick.
15. Run `dart run tool/generate_sql_column_notes.dart`; commit its output if it changed.
16. Run `dart run build_runner build --delete-conflicting-outputs` (unfiltered, in the background) for `database.g.dart`.

- [x] **Step 1: Pick the rung.** `git fetch origin`. Read `currentSchemaVersion` on `origin/main`, and grep the diffs of open pull requests for `from < [0-9]+` claims (`gh pr list --state open --json number` then `gh pr diff <n>` for those touching `lib/core/database/`). Take a number about 20 above the highest, and say in the rung's comment why it is that number.
- [x] **Step 2: Failing migration test**, on the shape of `test/core/database/migration_v620_chart_presets_test.dart`: the rung is in the ladder and is not the compatibility floor; a fresh database has the columns in order; an upgrade from the rung before creates the table (`NativeDatabase.memory(setup:)` with `PRAGMA user_version` and a minimal `divers` table); `beforeOpen` creates it on a current-version database that lacks it; a database with no `divers` table opens without it; deleting a diver removes their views.
- [x] **Step 3:** Run it. Expected: FAIL. Add the table, the helper, the rung, the backstop, items 1 to 5 and 16. Run. Expected: PASS.
- [x] **Step 4: Failing repository test:**
  - `create writes the row and marks it pending`; `getAll returns a diver's views by name, ignoring case, and no other diver's`.
  - `rename leaves config untouched` (byte for byte) and marks the row pending.
  - `replaceConfig keeps the id and the name`.
  - `delete removes the row and logs a deletion`.
  - `a write that changes no row marks nothing pending`.
  - `the tick fires on a write`.
- [x] **Step 5:** Run, FAIL, implement the repository and items 11 and 14, run, PASS.
- [x] **Step 6: Failing sync test**, on the shape of `chart_presets_sync_round_trip_test.dart`: single upsert, fetch, update and delete; batch upsert and fetch; a full export carries the rows; the registration asserts (`entityHasUpdatedAt`, `SyncData().toJson().keys`, `SyncRepository.hlcTargets`, `syncTableFor`); an older payload without the key reads as empty; a remote edit applied through `SyncService.debugApplyPayload` wins over an older local row and loses to a newer one.
- [x] **Step 7:** Run, FAIL, do items 6 to 9, 12, 13 and 15, run, PASS.
- [x] **Step 8:** Run, one path per run, every guard a new synced table answers to: `test/core/services/sync/sync_parent_refs_completeness_test.dart`, `sync_data_serializer_batch_coverage_test.dart`, `base_publish_streaming_parity_test.dart`, `sync_base_streaming_parity_test.dart`, `sync_hlc_target_registration_test.dart`, `media_clock_guard_test.dart`, `pending_child_export_test.dart`; `test/features/settings/presentation/conflicts/conflict_field_catalogue_coverage_test.dart`; `test/features/agent_access/data/records/record_catalog_guard_test.dart`; `test/features/agent_access/data/resources/schema_resource_test.dart`; `test/architecture/agent_write_coverage_test.dart`, `repository_tick_stream_test.dart`; `test/tool/demo_data/coverage_test.dart`, `coverage_check_test.dart`; `test/core/database/change_log/change_log_policy_test.dart`, `change_log_every_table_test.dart`; `test/core/database/open_check/expected_structure_test.dart`, `fresh_schema_declared_columns_test.dart`, `migration_column_names_test.dart`, `database_table_libraries_test.dart`; `test/features/divers/data/repositories/diver_delete_owned_tables_test.dart`; `test/features/change_log/presentation/change_log_labels_test.dart`; `test/l10n` guards. Expected: PASS. (These are the tests the skipped hook and CI would run for this change; they are named here because no by-path run reaches them otherwise.)
- [x] **Step 9:** `dart format .`, commit `feat(insights): a synced table for saved map views`.

---

### Task 11: A view's setup, and layers that declare their options

**Files:**
- Create: `lib/features/insights/domain/map/map_view.dart`, `lib/features/insights/presentation/map/views/map_layer_option.dart`, `lib/features/insights/presentation/providers/insights_map_view_providers.dart`
- Modify: `insights_map_layer.dart`; `sites_layer.dart`, `buddies_layer.dart`, `sightings_layer.dart`, `dive_centres_layer.dart`, `chambers_layer.dart`, `findings_layer.dart`, `grid_layer.dart`
- Test: `test/features/insights/domain/map/map_view_test.dart`, `insights_map_catalogue_test.dart`, `test/features/insights/presentation/providers/insights_map_view_providers_test.dart`

**Interfaces (produces):**

```dart
// map_layer_option.dart
/// One saved choice of a layer: where it lives and how it is written.
class MapLayerOption<T> {
  const MapLayerOption({required this.key, required this.provider,
      required this.encode, required this.decode});
  final String key;
  final StateProvider<T> provider;
  final Object? Function(T value) encode;      // JSON-ready
  final T Function(Object? json) decode;       // throws FormatException when unreadable
}
// insights_map_layer.dart: InsightsMapLayer gains
//   List<MapLayerOption<dynamic>> get savedOptions => const [];

// map_view.dart
const int kMapViewNameMax = 60;
class MapViewCamera extends Equatable { final double latitude, longitude, zoom, rotation; }
class MapViewSetup extends Equatable {
  final Set<String> layers;
  final Map<String, Map<String, Object?>> options;   // layer id to option key to value
  final MapTimeRange? time;                          // the dates asked for
}
class InsightsMapView extends Equatable {
  final String id, name; final MapViewSetup setup; final MapViewCamera? camera;
  final Map<String, Object?> raw;   // the decoded config, unknown keys and all
}
String encodeMapViewConfig(MapViewSetup setup, MapViewCamera? camera);
({MapViewSetup setup, MapViewCamera? camera, Map<String, Object?> raw})? decodeMapViewConfig(String config);
String? mapViewNameProblem(String name, Iterable<String> taken);  // 'needed' | 'tooLong' | 'inUse' | null; taken compared ignoring case

// insights_map_view_providers.dart
final currentMapViewSetupProvider = Provider<MapViewSetup>(...);       // enabled layers, every layer's savedOptions, the asked range
final defaultMapViewSetupProvider = Provider<MapViewSetup>(...);       // the opening setup
void applyMapViewSetup(WidgetRef ref, MapViewSetup setup);             // sets layers; sets or resets every option; sets the range; clears the selection
```

Options declared (key, provider, stored as):

| Layer | Key | Provider | Stored |
| --- | --- | --- | --- |
| sites | `sizeBy` | `siteMapSizeByProvider` | enum name |
| sites | `colorBy` | `siteMapColorByProvider` | `none`, `measure:<name>`, `category:<name>`, `compare` |
| sites | `currency` | `siteMapCurrencyChoiceProvider` | string or null |
| sites | `gearItem` | `siteMapGearItemChoiceProvider` | id or null |
| sites | `customField` | `siteMapCustomFieldKeyChoiceProvider` | key or null |
| sites | `compareGroup` | `siteMapCompareGroupChoiceProvider` | id or null |
| buddies | `buddy` | `mapBuddyChoiceProvider` | id or null |
| sightings | `species` | `mapSightingsSpeciesChoiceProvider` | id or null |
| diveCentres | `sizeBy` | `mapCentreSizeByProvider` | enum name |
| chambers | `rings` | `mapChamberRingsProvider` | bool |
| findings | `includeInfo` | `mapFindingsIncludeInfoProvider` | bool |
| grid | `show` | `mapGridShowProvider` | enum name |

(Use each layer's real id from its `id` getter for the layer key.)

- [x] **Step 1: Failing domain tests:**
  - `a setup round-trips through the config`, with and without a camera and a range.
  - `unknown top-level keys, unknown layers and unknown options are kept in raw and skipped in the setup`.
  - `a config that is not an object decodes to nothing`; `a setup with a malformed range decodes with no range`.
  - `setups are equal whatever the order of layers and keys`; `the camera takes no part in a setup's equality`.
  - `name problems`: empty or spaces is needed; 61 characters is tooLong; `Reef` against `reef` is inUse; a fine name is null.
- [x] **Step 2:** Run, FAIL, implement, PASS.
- [x] **Step 3: Failing catalogue tests:**
  - `every layer's saved options round-trip their defaults`: for each layer and option, `decode(encode(default)) == default`.
  - `option keys are unique within a layer`.
  - `every StateProvider an InsightsMapLayer's option rows write is declared`: the test lists the twelve providers above and asserts each is in some layer's `savedOptions`, so a new option cannot be left out of views unnoticed.
  - `an unreadable value leaves the option at its default` (`colorBy: 'measure:noSuchMeasure'`).
- [x] **Step 4: Failing provider tests:**
  - `the current setup follows the layers, an option and the asked range`.
  - `applying a setup turns its layers on and every other off, sets its options and resets the rest to their defaults`.
  - `applying a setup with a range outside the track keeps the asked range and shows All time`.
  - `the default setup equals the current setup when the map opens`.
- [x] **Step 5:** Implement. Run the three test files. Expected: PASS.
- [x] **Step 6:** `dart format .`, commit `feat(insights): a map view's setup, and layers that declare their options`.

---

### Task 12: The View menu

**Files:**
- Create: `lib/features/insights/presentation/map/views/map_view_menu.dart`, `map_view_save_dialog.dart`, `map_view_manage_dialog.dart`
- Modify: `insights_map_panel.dart`, `pages/insights_map_page.dart`, `insights_map_view_providers.dart`
- Test: `test/features/insights/presentation/map/views/map_view_menu_test.dart`, `map_view_dialogs_test.dart`, `test/features/insights/presentation/pages/insights_map_page_views_test.dart`

**Interfaces (produces):**

```dart
// insights_map_view_providers.dart
class MapViews extends Equatable { final String? diverId; final List<InsightsMapView> views; }   // stamped, by name
final insightsMapViewsProvider = FutureProvider<MapViews>(...);                 // validatedCurrentDiverIdProvider
final insightsMapViewsShownProvider = Provider<AsyncValue<List<InsightsMapView>>>(...);
sealed class ActiveMapView {}   // ActiveMapViewDefault, ActiveMapViewCustom, ActiveMapViewSaved(view)
final activeMapViewProvider = Provider<ActiveMapView>(...);

// insights_map_panel.dart
class InsightsMapPanel extends ConsumerWidget {
  const InsightsMapPanel({super.key, required this.onClose,
      required this.readCamera, required this.moveCamera});
  final MapViewCamera Function() readCamera;
  final void Function(MapViewCamera camera) moveCamera;
}
```

Keys: `insights_map_view_menu`, `insights_map_view_saveName`, `insights_map_view_rememberPlace`, `insights_map_view_saveButton`, `insights_map_view_row_<id>`.

- [x] **Step 1: Failing menu tests:**
  - `reads Default on the opening setup, a view's name on its setup, Custom otherwise`; `moving the map does not change the name`.
  - `lists Default, then the views by name, then Save and Manage`; `Manage is absent with no view`; `in a view-only browser Save and Manage are absent and a view still applies`.
  - `picking a view applies its setup and, with a place, calls moveCamera`; `picking Default applies the opening setup and does not move the camera`; `picking closes an open card`.
  - `after a diver switch the menu lists none of the previous diver's views` (pending, then failed).
  - `a view that cannot be read is not listed and not deleted` (a row whose `config` is not a JSON object).
  - `a long view name is cut in the row at 360 px`.
- [x] **Step 2:** Run, FAIL, implement, PASS.
- [x] **Step 3: Failing dialog tests:**
  - `Save with an empty name shows insights_map_view_nameNeeded and writes nothing`; `61 characters shows nameTooLong`.
  - `Save writes the current setup, with the camera when the switch is on and without it when off`.
  - `a name in use, ignoring case, asks before replacing, and Replace writes that view's config and keeps its id`.
  - `a failed write shows insights_map_view_saveFailed and keeps the dialog open`.
  - `Rename to a name in use is refused with nameInUse`; `Rename writes the name only`.
  - `Delete asks first, then removes the view`.
- [x] **Step 4:** Run, FAIL, implement, PASS.
- [x] **Step 5: Failing page tests:** `the View row is at the top of the panel, above Your dives`; `a saved place eases the camera there`; `saving reads the camera's centre, zoom and rotation`.
- [x] **Step 6:** Implement the page's two callbacks (`MapCameraAnimator`). Run. Expected: PASS.
- [x] **Step 7:** `dart format .`, commit `feat(insights): save, apply and manage map views`.

---

### Task 13: Ends of the range, screenshots, pull request

- [x] **Step 1:** Add to `insights_map_page_time_test.dart` and `insights_map_page_views_test.dart`: a 5-dive, 2-site fixture and a 15,000-dive, 2,000-site fixture each render the strip, a comparison, the grid and the totals box at 360x740 and 1400x900 without overflow; the same at 2x text and in Arabic.
- [x] **Step 2:** `flutter analyze` (whole repo). Expected: no issues. Run every test file this plan created or changed, one path per run.
- [x] **Step 3: After screenshots.** Extend the shots test: the strip open at All time and narrowed, mid-Play build-up, a comparison with its legend and card, the grid at two zooms with a card, the totals box, the View menu open, the save dialog; desktop and phone, light and dark. Run with `--dart-define=STAGE=after`, copy the PNGs to the scratchpad, then delete `test/_pr_shots/`.
- [x] **Step 4:** Add "Settled while building" to the spec for anything that differed, and "As built" to this plan. Commit `docs(insights): what was settled while building the map's time and comparison step`.
- [x] **Step 5:** `git fetch origin`; rebase as Global Constraints say; re-check the schema rung against main and the open pull requests. `git push --no-verify -u origin insights-map-step-6-time-comparison`.
- [x] **Step 6:** Open the pull request from the template: `Closes #6431`, `Part of #5870`, the spec and plan linked, Follow-ups listing Task 3, the screenshots attached through the project's secret gist (re-list the gists first; `pngquant` the images).
