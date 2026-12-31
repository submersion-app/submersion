# Insights Map Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, in this session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A Map category in Insights with a layer catalogue, a layers panel, a legend, and three layers (Sites, Dive density, Journey lines) that follow the Insights filter.

**Architecture:** SQL aggregates (one row per site) in a new `InsightsRepository` part file feed Riverpod providers. Each layer is one `InsightsMapLayer` object in a catalogue; the page, panel and legend read the catalogue and never name a layer. Pure-Dart domain code owns scales, combining and category ranking.

**Tech Stack:** Flutter, Riverpod, Drift `customSelect`, flutter_map 8, flutter_map_marker_cluster.

**Spec:** `docs/design/specs/2026-12-18-insights-map-design.md`. Issue #5871, part of #5870.

## Global Constraints

- Every SQL read over `dives` goes through `_diveFilter(filter, alias: 'd')` (applies `DiveStatsScope` and the Insights filter). The new part file is added to `_censusFiles` in `test/core/database/dive_stats_scope_census_test.dart`.
- Durations read `measuredRuntimeSecondsSql`.
- A dive is **on the map** when its site has latitude and longitude, both non-null, latitude in -90..90 and longitude in -180..180.
- No schema change, no new setting. All state is session-only `StateProvider`s.
- No colour literal in a widget. Data colours come from `MapDataColors`; surfaces and text from the theme.
- English strings use American spelling ("Color by"), as `app_en.arb` does.
- Every new string goes into all 12 ARB files (`ar de en es fr he hu it ja nl pt zh`) with a real translation; `flutter gen-l10n` runs last, after every ARB is edited.
- `?` placeholders bind in SQL text order. A subquery in the SELECT list or FROM clause takes its params before the outer WHERE.
- Files under 800 lines. Test ids come from a counter, not the clock. Paths use `p.join`.
- Map widget tests: `...await getBaseOverrides()`, `serveFakeHost('tile.openstreetmap.org')` in `setUp`, finite `pump`s (never `pumpAndSettle`), `tester.view.physicalSize` with `devicePixelRatio = 1.0` and a reset in `addTearDown`.
- Local test runs name test files by path. Never a folder.
- Commits are `feat(insights): ...` (or `test`, `i18n`, `refactor`) with no attribution lines.

## Review Focus

1. **Two sites at the same coordinates.** A merged bubble must count both. Markers are keyed by site id, never looked up by `LatLng` (Task 9).
2. **Every site lacks the chosen measure**, or the filter matches nothing. No crash, no divide by zero; legend shows "No data" only, or the empty state (Tasks 2, 9, 11).
3. **Size by time when no dive has a runtime.** The largest value is 0; every bubble draws at the minimum radius (Task 2).
4. **Bind order with a second diver and a second site.** Each repository test seeds another diver's dives and a second site that must not leak into the result (Tasks 3 to 5).
5. **A dive type id with no name, or a category key this build does not know.** The legend and card show the fallback label, not a blank (Task 9).

---

## File Structure

Create under `lib/features/insights/`:

| File | Responsibility |
| --- | --- |
| `domain/map/site_map_values.dart` | `SumCount`, `SiteMapValues`, `SiteMapAggregate`, `SiteJourneyPair` |
| `domain/map/site_map_options.dart` | `SiteMapSizeBy`, `SiteMapMeasure`, `SiteMapCategory`, `SiteMapColorBy` |
| `domain/map/site_map_scales.dart` | quantile classes, bubble radius, category ranking |
| `data/repositories/insights_repository_map.dart` | part file: aggregates, category counts, journey pairs |
| `presentation/providers/insights_map_providers.dart` | data and state providers |
| `presentation/map/insights_map_layer.dart` | the layer contract |
| `presentation/map/insights_map_catalogue.dart` | the list of layers, enabled-set provider |
| `presentation/map/layers/sites_layer.dart` | Sites layer object and its map layer widget |
| `presentation/map/layers/site_bubble.dart` | one bubble, site or merged |
| `presentation/map/layers/sites_options.dart` | Size by and Color by pickers |
| `presentation/map/layers/sites_legend.dart` | Sites legend block |
| `presentation/map/layers/density_layer.dart` | Density layer object, widget, legend |
| `presentation/map/layers/journey_layer.dart` | Journey layer object, widget, legend |
| `presentation/map/insights_map_panel.dart` | the layers panel body |
| `presentation/map/insights_map_legend.dart` | stacks the enabled layers' legend blocks |
| `presentation/map/site_map_card.dart` | the tapped-site card |
| `presentation/formatters/site_map_labels.dart` | option names, value text in diver units, category key labels |
| `presentation/pages/insights_map_page.dart` | the page |

Create elsewhere: `lib/core/theme/map_data_colors.dart`, `lib/features/maps/presentation/widgets/basemap_radio_list.dart`.

Modify: `insights_repository.dart` (one `part` line), `insights_repository_chart_dives.dart` (two id loaders in the mixin), `map_layers_button.dart`, `map_corner_controls.dart`, `insights_list_content.dart`, `insights_page.dart`, `app_router.dart`, `nav_shortcuts.dart`, `nav_shortcut_pages.dart`, all 12 ARBs and generated l10n, `docs/developer/ui-conventions.md`, the spec (palette location wording).

Tests mirror the paths under `test/`.

---

### Task 1: Domain values and options

**Files:**
- Create: `lib/features/insights/domain/map/site_map_values.dart`, `lib/features/insights/domain/map/site_map_options.dart`
- Test: `test/features/insights/domain/map/site_map_values_test.dart`

**Interfaces (Produces):**

```dart
class SumCount {
  const SumCount(this.sum, this.count);
  static const zero = SumCount(0, 0);
  final double sum; final int count;
  double? get mean;                    // null when count == 0
  SumCount operator +(SumCount other);
}

class SiteMapValues {
  const SiteMapValues({required this.diveCount, required this.runtimeSeconds,
    this.deepestMeters, this.averageDepth = SumCount.zero,
    this.waterTemperature = SumCount.zero, this.rating = SumCount.zero});
  final int diveCount; final int runtimeSeconds; final double? deepestMeters;
  final SumCount averageDepth, waterTemperature, rating;
  double? measure(SiteMapMeasure m);   // deepest: deepestMeters; others: mean
  double size(SiteMapSizeBy s);        // dives: diveCount; time: runtimeSeconds; same: 1
  static SiteMapValues combine(Iterable<SiteMapValues> parts);
}

class SiteMapAggregate {               // Equatable on siteId
  final String siteId; final String name;
  final double latitude, longitude; final SiteMapValues values;
}

class SiteJourneyPair {
  final String siteAId, siteBId;
  final double latitudeA, longitudeA, latitudeB, longitudeB;
  final int trips; final DateTime lastTravelled;
}

enum SiteMapSizeBy { dives, time, same }
enum SiteMapMeasure { deepest, averageDepth, waterTemperature, rating }
enum SiteMapCategory { diveType, gas, circuit, entry, waterType, visibility }

sealed class SiteMapColorBy { const SiteMapColorBy(); }
final class SiteMapColorNone extends SiteMapColorBy { const SiteMapColorNone(); }
final class SiteMapColorMeasure extends SiteMapColorBy { final SiteMapMeasure measure; }
final class SiteMapColorCategory extends SiteMapColorBy { final SiteMapCategory category; }
```

`SiteMapColorBy` subclasses implement `==` and `hashCode` (they are provider state and family keys). Every class has `copyWith` where it has more than one field a caller would change (`SiteMapValues`).

- [ ] **Step 1: Write the failing tests**

```dart
test('combine adds counts and time', () {
  final c = SiteMapValues.combine([
    const SiteMapValues(diveCount: 3, runtimeSeconds: 600),
    const SiteMapValues(diveCount: 2, runtimeSeconds: 300),
  ]);
  expect(c.diveCount, 5);
  expect(c.runtimeSeconds, 900);
});
test('combine takes the deepest and skips nulls', () {
  final c = SiteMapValues.combine([
    const SiteMapValues(diveCount: 1, runtimeSeconds: 0, deepestMeters: 18),
    const SiteMapValues(diveCount: 1, runtimeSeconds: 0),
    const SiteMapValues(diveCount: 1, runtimeSeconds: 0, deepestMeters: 42),
  ]);
  expect(c.deepestMeters, 42);
});
test('combine weights a mean by the dives that have a value', () {
  // 200 dives averaging 10, 2 dives averaging 30: (2000 + 60) / 202.
  final c = SiteMapValues.combine([
    const SiteMapValues(diveCount: 200, runtimeSeconds: 0,
        waterTemperature: SumCount(2000, 200)),
    const SiteMapValues(diveCount: 5, runtimeSeconds: 0,
        waterTemperature: SumCount(60, 2)),
  ]);
  expect(c.measure(SiteMapMeasure.waterTemperature), closeTo(10.198, 0.001));
});
test('a measure nobody recorded is null, not zero', () {
  const v = SiteMapValues(diveCount: 4, runtimeSeconds: 0);
  expect(v.measure(SiteMapMeasure.rating), isNull);
  expect(v.measure(SiteMapMeasure.deepest), isNull);
});
test('combine of nothing is an empty value', () {
  final c = SiteMapValues.combine(const []);
  expect(c.diveCount, 0);
  expect(c.measure(SiteMapMeasure.averageDepth), isNull);
});
test('size reads dives, seconds, or one', () { /* 7 dives, 1200 s -> 7, 1200, 1 */ });
test('color choices compare by value', () {
  expect(const SiteMapColorMeasure(SiteMapMeasure.rating),
      const SiteMapColorMeasure(SiteMapMeasure.rating));
  expect(const SiteMapColorCategory(SiteMapCategory.gas),
      isNot(const SiteMapColorCategory(SiteMapCategory.entry)));
});
```

- [ ] **Step 2: Run** `flutter test test/features/insights/domain/map/site_map_values_test.dart`. Expected: fails to compile (types missing).
- [ ] **Step 3: Implement** the two files to the interface above.
- [ ] **Step 4: Run** the same file. Expected: all pass.
- [ ] **Step 5: Commit** `feat(insights): site map values and options`.

### Task 2: Scales and category ranking

**Files:**
- Create: `lib/features/insights/domain/map/site_map_scales.dart`
- Test: `test/features/insights/domain/map/site_map_scales_test.dart`

**Interfaces (Produces):**

```dart
/// Key a category query emits for a dive with no value.
const String kSiteMapNoValueKey = '';

/// Ascending boundaries between up to [classes] quantile classes. Length is
/// (number of classes - 1); empty for zero or one distinct value.
List<double> quantileBreaks(Iterable<double> values, {int classes = 5});

/// The class of [value]: the number of breaks it is greater than or equal to.
int quantileClass(double value, List<double> breaks);

const double kSiteBubbleMinRadius = 6;
const double kSiteBubbleMaxRadius = 28;
const double kMergedBubbleMaxRadius = 36;

/// Area proportional to value. [maxValue] <= 0 or a non-finite value gives
/// [min]. Values above [maxValue] grow up to [cap].
double bubbleRadius(double value, double maxValue,
    {double min = kSiteBubbleMinRadius, double max = kSiteBubbleMaxRadius,
     double cap = kMergedBubbleMaxRadius});

/// The recorded key with the most dives; ties go to the smaller key. Null
/// when every dive is under [kSiteMapNoValueKey] or [counts] is empty.
String? dominantKey(Map<String, int> counts);

/// The recorded keys ordered by total dives across [perSite], most first,
/// ties by key. At most [limit].
List<String> rankedKeys(Iterable<Map<String, int>> perSite, {int limit = 7});

/// Adds per-key counts, for a merged bubble.
Map<String, int> combineKeyCounts(Iterable<Map<String, int>> parts);
```

Radius formula: `min + (max - min) * sqrt(value / maxValue)`, clamped to `[min, cap]`.

Quantile rule: sort the values; for class boundary `i` of `n` classes take the value at index `ceil(i * length / n)` (clamped); drop duplicates and any boundary equal to the smallest value.

- [ ] **Step 1: Write the failing tests**

```dart
test('ten spread values make five classes', () {
  final b = quantileBreaks([1, 2, 3, 4, 5, 6, 7, 8, 9, 10].map((e) => e.toDouble()));
  expect(b, [3, 5, 7, 9]);
  expect(quantileClass(1, b), 0);
  expect(quantileClass(3, b), 1);
  expect(quantileClass(10, b), 4);
});
test('three distinct values make three classes', () {
  final b = quantileBreaks([5, 5, 5, 20, 20, 40].map((e) => e.toDouble()));
  expect(b, [20, 40]);
});
test('one value, or none, makes one class', () {
  expect(quantileBreaks(const [12]), isEmpty);
  expect(quantileBreaks(const []), isEmpty);
  expect(quantileBreaks(const [7, 7, 7]), isEmpty);
  expect(quantileClass(7, const []), 0);
});
test('radius follows the square root', () {
  expect(bubbleRadius(100, 100), kSiteBubbleMaxRadius);
  expect(bubbleRadius(25, 100), 6 + 22 * 0.5);
  expect(bubbleRadius(0, 100), kSiteBubbleMinRadius);
});
test('a zero or missing maximum gives the minimum radius', () {
  expect(bubbleRadius(0, 0), kSiteBubbleMinRadius);
  expect(bubbleRadius(5, 0), kSiteBubbleMinRadius);
  expect(bubbleRadius(double.nan, 10), kSiteBubbleMinRadius);
});
test('a merged bubble may pass the site maximum up to the cap', () {
  expect(bubbleRadius(400, 100), kMergedBubbleMaxRadius);
});
test('no value never wins while a dive has one', () {
  expect(dominantKey({kSiteMapNoValueKey: 37, 'shore': 3}), 'shore');
  expect(dominantKey({kSiteMapNoValueKey: 9}), isNull);
  expect(dominantKey(const {}), isNull);
});
test('a tie goes to the smaller key whatever the insertion order', () {
  expect(dominantKey({'shore': 4, 'boat': 4}), 'boat');
  expect(dominantKey({'boat': 4, 'shore': 4}), 'boat');
});
test('ranked keys take the top seven and leave out no value', () {
  final keys = rankedKeys([
    {'a': 1, 'b': 9, kSiteMapNoValueKey: 50},
    {'c': 5, 'd': 4, 'e': 3, 'f': 2, 'g': 2, 'h': 1, 'a': 1},
  ]);
  expect(keys, ['b', 'c', 'd', 'e', 'a', 'f', 'g']);
});
test('combining key counts adds them', () {
  expect(combineKeyCounts([{'a': 1, 'b': 2}, {'a': 3}]), {'a': 4, 'b': 2});
});
```

- [ ] **Step 2: Run** the test file. Expected: fails to compile.
- [ ] **Step 3: Implement** `site_map_scales.dart`.
- [ ] **Step 4: Run** the test file. Expected: all pass.
- [ ] **Step 5: Commit** `feat(insights): map quantile classes, bubble sizes and category ranking`.

### Task 3: Repository, site aggregates and dive id loaders

**Files:**
- Create: `lib/features/insights/data/repositories/insights_repository_map.dart`
- Modify: `insights_repository.dart` (add `part 'insights_repository_map.dart';` and the import of the domain files), `insights_repository_chart_dives.dart` (mixin), `test/core/database/dive_stats_scope_census_test.dart` (`_censusFiles`)
- Test: `test/features/insights/data/repositories/insights_repository_map_test.dart`

**Interfaces (Produces):**

```dart
// insights_repository_map.dart, library-private, used by both files:
String _siteOnMapSql(String s);   // the on-map predicate over alias s

extension InsightsRepositoryMap on InsightsRepository {
  Future<List<SiteMapAggregate>> getSiteMapAggregates({
    String? diverId, DiveFilterState filter = const DiveFilterState()});
}

// added to mixin InsightsChartDives, so a widget test can fake them:
Future<List<String>> getSiteMapDiveIds({required String siteId,
    String? diverId, DiveFilterState filter = const DiveFilterState()});
Future<List<String>> getOffMapDiveIds({
    String? diverId, DiveFilterState filter = const DiveFilterState()});
```

SQL shape for the aggregates: `FROM dives d JOIN dive_sites s ON s.id = d.site_id WHERE <on map> <diver> <df.clause> GROUP BY s.id`, selecting `COUNT(d.id)`, `COALESCE(SUM(<measuredRuntimeSecondsSql('d')>), 0)`, `MAX(d.max_depth)`, and for each of `avg_depth`, `water_temp`, `rating` a `SUM(col)` and `COUNT(col)`. `getOffMapDiveIds` is `LEFT JOIN dive_sites s` with `NOT (<on map>)` or `d.site_id IS NULL`; write it as `(s.id IS NULL OR NOT (...))` so a NULL coordinate is caught.

Test helpers (local closures, as the neighbouring tests do): `insertDiver`, `insertSite({double? lat, double? lon, String? name})`, `insertDive({required String? siteId, String? diverId, DateTime? at, double? maxDepth, double? avgDepth, double? waterTemp, int? rating, int? runtime, bool excluded = false, bool planned = false})`, ids from a counter.

- [ ] **Step 1: Write the failing tests** (one `test` each):
  - one row per on-map site, with name and coordinates: two sites, 3 and 1 dives, expect 2 rows and `diveCount` 3 and 1
  - sums and counts skip nulls: 3 dives with `waterTemp` 20, 22, null gives `waterTemperature == SumCount(42, 2)`; `rating` all null gives `SumCount.zero`
  - deepest is the maximum of `max_depth`; a site whose dives have none gives null
  - time underwater adds measured runtime: runtimes 600 and 900 give 1500
  - planned and excluded dives are left out (a site holding only those dives returns no row)
  - another diver's dives are left out when `diverId` is given
  - the filter narrows: a `DiveFilterState` matching one site's dives returns that site only (build the filter the way `insights_dive_filters_test.dart` does)
  - a site with null latitude, null longitude, latitude 91 or longitude 181 is not returned
  - `getOffMapDiveIds` returns exactly: the dive with no site, and the dives at each bad-coordinate site; not planned or excluded dives; not another diver's
  - `getSiteMapDiveIds` returns that site's in-scope dives only, and honours diver and filter
- [ ] **Step 2: Run** `flutter test test/features/insights/data/repositories/insights_repository_map_test.dart`. Expected: fails to compile.
- [ ] **Step 3: Implement.** Add the part file to `_censusFiles`.
- [ ] **Step 4: Run** the test file and `flutter test test/core/database/dive_stats_scope_census_test.dart`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(insights): per-site map aggregates and dive id loaders`.

### Task 4: Repository, category counts

**Files:**
- Modify: `insights_repository_map.dart`
- Test: `test/features/insights/data/repositories/insights_repository_map_categories_test.dart`

**Interfaces (Produces):**

```dart
/// siteId -> key -> dives. A dive with no value is under kSiteMapNoValueKey.
Future<Map<String, Map<String, int>>> getSiteMapCategoryCounts({
  required SiteMapCategory category,
  required VisibilityScales scales,
  String? diverId,
  DiveFilterState filter = const DiveFilterState(),
});
```

Key expression per category, each wrapped in `COALESCE(<expr>, '')`:

| Category | Expression |
| --- | --- |
| `gas` | `CASE WHEN d.excluded_from_gas_stats = 0 AND d.dive_mode <> 'gauge' THEN ${diveGasClassSql('d')} END` |
| `circuit` | `NULLIF(d.dive_mode, '')` |
| `entry` | `COALESCE(NULLIF(d.entry_method, ''), ${singleSiteEntryMethodSql('s.entry_method')})` |
| `waterType` | `${diveEffectiveWaterTypeSql('d')}` |
| `visibility` | the `bucket` of `_visibilityBucketQuery`, joined as `LEFT JOIN (<its sql>) v ON v.id = d.id`; its params come first in the bind list because the subquery text precedes the WHERE |
| `diveType` | two selects joined by `UNION ALL`: `dive_dive_types ddt JOIN dives d` keyed by `ddt.dive_type_id`, and dives with `NOT EXISTS` a `dive_dive_types` row keyed `''`; the params are bound twice, once per select |

All use `_diveFilter(filter, alias: 'd')` with the plain scope and the on-map predicate.

- [ ] **Step 1: Write the failing tests:**
  - `circuit`: 2 `oc` and 1 `ccr` at a site gives `{'oc': 2, 'ccr': 1}`
  - `gas`: a nitrox dive, an air dive, a nitrox dive with `excludedFromGasStats`, and a gauge-mode dive give `{'nitrox': 1, 'air': 1, '': 2}`; the counts add up to the site's dive count from `getSiteMapAggregates`
  - `entry`: a dive with its own method, a dive falling back to a single-method site, and a dive at a site listing two methods (no value)
  - `waterType`: a dive with its own, a dive taking its site's, a dive with neither
  - `visibility`: a measured distance, a closed range inside one band, a range spanning bands, a legacy text value, and a dive with none; keys equal the ones `getVisibilityDistribution` emits for the same data, plus `''`
  - `diveType`: a dive with two types counts once under each; a dive with none is under `''`
  - for every category: planned and excluded dives, another diver's dives, off-map sites and filtered-out dives are absent (one parameterised test over `SiteMapCategory.values` with a second diver and a second site seeded)
- [ ] **Step 2: Run** the test file. Expected: fails to compile.
- [ ] **Step 3: Implement** with one private `_categoryQuery(category, ...)` returning `({String sql, List<Object?> params})`.
- [ ] **Step 4: Run** the test file and the census test. Expected: all pass.
- [ ] **Step 5: Commit** `feat(insights): per-site category counts for the map`.

### Task 5: Repository, journey pairs

**Files:**
- Modify: `insights_repository_map.dart`
- Test: `test/features/insights/data/repositories/insights_repository_map_journey_test.dart`

**Interfaces (Produces):**

```dart
Future<List<SiteJourneyPair>> getSiteJourneyPairs({
  String? diverId, DiveFilterState filter = const DiveFilterState()});
```

SQL:

```sql
WITH placed AS (
  SELECT d.site_id AS site_id, d.dive_date_time AS t,
         LAG(d.site_id) OVER (ORDER BY d.dive_date_time, d.id) AS prev_site
  FROM dives d JOIN dive_sites s ON s.id = d.site_id
  WHERE <on map> <diver> <df.clause>
), hops AS (
  SELECT MIN(site_id, prev_site) AS a, MAX(site_id, prev_site) AS b, t
  FROM placed WHERE prev_site IS NOT NULL AND prev_site <> site_id
)
SELECT a, b, COUNT(*) AS trips, MAX(t) AS last_t,
       sa.latitude AS lat_a, sa.longitude AS lon_a,
       sb.latitude AS lat_b, sb.longitude AS lon_b
FROM hops JOIN dive_sites sa ON sa.id = a JOIN dive_sites sb ON sb.id = b
GROUP BY a, b ORDER BY last_t
```

- [ ] **Step 1: Write the failing tests:**
  - A, A, B, A in date order gives one pair (A, B) with `trips == 2` and `lastTravelled` the last dive's date
  - A, B, C gives two pairs, ordered oldest first
  - repeat dives at one site give no pair
  - a dive with no site between A and B is skipped: A, (no site), B gives one pair (A, B)
  - a dive at an off-map site between A and B is skipped the same way
  - planned and excluded dives, and another diver's dives, do not create or break a pair
  - `siteAId` is always the smaller id, whichever direction was travelled first
  - coordinates on the pair are those of the two sites
- [ ] **Step 2: Run** the test file. Expected: fails to compile.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the test file and the census test. Expected: all pass.
- [ ] **Step 5: Commit** `feat(insights): journey pairs between consecutive sites`.

### Task 6: Map data palette

**Files:**
- Create: `lib/core/theme/map_data_colors.dart`
- Modify: `docs/developer/ui-conventions.md` (one row in the Colour roles table: "Data drawn on a map: bubbles, classes, categories | `MapDataColors`. Fixed, no light/dark, because tiles don't follow the theme | `lib/core/theme/map_data_colors.dart`"); the spec's two "added to `AppColors`" phrases become "in `MapDataColors`, beside `MapTrackColors`"
- Test: `test/core/theme/map_data_colors_test.dart`

**Interfaces (Produces):**

```dart
abstract final class MapDataColors {
  /// Five classes, low to high. Colour-blind safe, monotonic in lightness.
  static const List<Color> sequential;   // length 5
  /// Up to seven categories.
  static const List<Color> categorical;  // length 7
  static const Color other;              // keys past the seventh
  static const Color noData;             // a site with no value
  static const Color single;             // "One color"
  static const Color outline;            // drawn around every bubble
  /// The class colour for [index] of [classCount] classes, spread across the
  /// ramp so two classes use its ends.
  static Color sequentialAt(int index, int classCount);
}
```

Gas keys use `AppColors.air`, `AppColors.nitrox`, `AppColors.trimix` (resolved in Task 9's labels file, not here).

- [ ] **Step 1: Write the failing tests:** `sequential` has 5 entries and strictly decreasing relative luminance; `categorical` has 7 distinct entries, none equal to `other` or `noData`; every data colour has a contrast ratio of at least 3.0 against `outline` (use the helper in `lib/core/theme/contrast_ratio.dart`, as `map_track_colors_test.dart` does); `sequentialAt(0, 1)` is the middle colour, `sequentialAt(0, 2)` and `sequentialAt(1, 2)` are the two ends, `sequentialAt(i, 5)` is `sequential[i]`.
- [ ] **Step 2: Run** `flutter test test/core/theme/map_data_colors_test.dart`. Expected: fails to compile.
- [ ] **Step 3: Implement.** Pick values that satisfy the tests; white outline.
- [ ] **Step 4: Run** the test file. Expected: all pass.
- [ ] **Step 5: Commit** `feat(maps): fixed palette for data drawn on a map`.

### Task 7: Shared map controls

**Files:**
- Create: `lib/features/maps/presentation/widgets/basemap_radio_list.dart`
- Modify: `map_layers_button.dart` (use the new widget), `map_corner_controls.dart`
- Test: `test/features/maps/presentation/widgets/basemap_radio_list_test.dart`; add cases to `test/features/maps/presentation/widgets/map_corner_controls_test.dart`

**Interfaces (Produces):**

```dart
/// The basemap radio rows, one per MapStyle, bound to settingsProvider.
/// Keys stay 'map_layers_basemap_<style.name>'.
class BasemapRadioList extends ConsumerWidget { const BasemapRadioList({super.key}); }

class MapCornerControls extends StatelessWidget {
  const MapCornerControls({super.key, this.controller, this.onLocated,
      this.layersButton, this.onFitAll});
  /// Replaces the standard layers menu button, for a map that shows the
  /// basemap and overlay controls somewhere else.
  final Widget? layersButton;
  /// Adds a fit-all button under the layers button.
  final VoidCallback? onFitAll;
}

/// A round 44 px control face matching the corner column; public so a caller
/// can build its own layers button.
class MapRoundControl extends StatelessWidget {
  const MapRoundControl({super.key, required this.child});
}
```

`_RoundControl` is renamed `MapRoundControl` and made public. The fit-all button's tooltip is the existing `diveLog_map_tooltip_fitAllSites`, icon `Icons.zoom_out_map`.

- [ ] **Step 1: Write the failing tests:** `BasemapRadioList` shows one row per `MapStyle` and marks the current one selected; tapping another calls `setMapStyle` (follow `map_layers_button_test.dart`'s harness). `MapCornerControls(layersButton: X)` shows X and no `MapLayersButton`; with no `layersButton` it still shows `MapLayersButton`; `onFitAll` adds a button that calls it.
- [ ] **Step 2: Run** both test files. Expected: the new cases fail.
- [ ] **Step 3: Implement.** `MapLayersButton` renders `const BasemapRadioList()` in place of its inline tiles.
- [ ] **Step 4: Run** both files plus `test/features/maps/presentation/widgets/map_layers_button_test.dart`. Expected: all pass.
- [ ] **Step 5: Commit** `refactor(maps): reusable basemap list and replaceable corner controls`.

### Task 8: Strings

**Files:**
- Modify: `lib/l10n/arb/app_*.arb` (12 files), generated `app_localizations*.dart`

Keys, English values (placeholders typed in `app_en.arb` only; plural counts are `int`):

| Key | English |
| --- | --- |
| `insights_category_map_title` | Map |
| `insights_category_map_subtitle` | Your dives, layer by layer |
| `insights_map_layers_title` | Layers |
| `insights_map_layers_show` | Show layers |
| `insights_map_layers_hide` | Hide layers |
| `insights_map_group_yourDives` | Your dives |
| `insights_map_layer_sites` | Sites |
| `insights_map_layer_density` | Dive density |
| `insights_map_layer_journey` | Journey lines |
| `insights_map_sizeBy` | Size by |
| `insights_map_colorBy` | Color by |
| `insights_map_size_dives` | Dives |
| `insights_map_size_time` | Time underwater |
| `insights_map_size_same` | Same size |
| `insights_map_color_none` | One color |
| `insights_map_color_measures` | Measures |
| `insights_map_color_categories` | Categories |
| `insights_map_measure_deepest` | Deepest depth |
| `insights_map_measure_averageDepth` | Average depth |
| `insights_map_measure_waterTemperature` | Water temperature |
| `insights_map_measure_rating` | Rating |
| `insights_map_category_diveType` | Dive type |
| `insights_map_category_gas` | Gas |
| `insights_map_category_circuit` | Circuit |
| `insights_map_category_entry` | Entry |
| `insights_map_category_waterType` | Water type |
| `insights_map_category_visibility` | Visibility |
| `insights_map_legend_noData` | No data |
| `insights_map_legend_other` | Other |
| `insights_map_legend_size` | Size: {measure} |
| `insights_map_legend_densityLow` | Fewer dives |
| `insights_map_legend_densityHigh` | More dives |
| `insights_map_legend_journey` | Thicker lines are traveled more often. Fainter lines are older. |
| `insights_map_offMap` | `{count, plural, one{{count} dive isn't on the map} other{{count} dives aren't on the map}}` |
| `insights_map_card_dives` | `{count, plural, one{{count} dive} other{{count} dives}}` |
| `insights_map_card_viewDives` | View dives |
| `insights_map_card_openSite` | Open site |
| `insights_map_cluster_sites` | `{count, plural, one{{count} site} other{{count} sites}}` |
| `insights_map_empty_title` | No dives on the map yet |
| `insights_map_empty_body` | Dives appear here once their sites have coordinates. |
| `insights_map_semantics_site` | {name}, {dives} |

Before adding, grep `app_en.arb` for an existing key that already says the same thing in the same grammatical role (for example the gas, circuit, entry, water type and visibility band labels the Insights cards use, which Task 9 reuses for category keys); do not duplicate one.

- [ ] **Step 1:** Insert the keys into `app_en.arb` by anchor line beside `insights_category_geographic_title`, textually (no JSON round-trip), with `@` metadata for the four keys that have placeholders.
- [ ] **Step 2:** Insert a real translation of every key into the 11 other ARBs, after the same anchor key in each file. Plurals use each language's CLDR categories (Arabic: zero, one, two, few, many, other). Match each file's existing words for dive, site, depth and layer.
- [ ] **Step 3:** Verify with a script: every file still parses as JSON; `git diff --numstat -- lib/l10n/arb` shows the same added count and 0 removed for every locale file.
- [ ] **Step 4:** Run `flutter gen-l10n`, then `flutter test test/l10n/arb_parity_test.dart test/l10n/untranslated_english_values_test.dart test/l10n/arb_no_duplicate_keys_test.dart` plus the plural test files in `test/l10n/`. Expected: all pass. Spot-check `grep -A1 "get insights_map_layers_title" lib/l10n/arb/app_localizations_de.dart` is German.
- [ ] **Step 5: Commit** `i18n: strings for the Insights map`.

### Task 9: Providers, layer contract, Sites layer

**Files:**
- Create: `presentation/providers/insights_map_providers.dart`, `presentation/map/insights_map_layer.dart`, `presentation/formatters/site_map_labels.dart`, `presentation/map/layers/site_bubble.dart`, `sites_layer.dart`, `sites_options.dart`, `sites_legend.dart`, `presentation/map/site_map_card.dart`
- Test: `test/features/insights/presentation/map/sites_layer_test.dart`, `test/features/insights/presentation/formatters/site_map_labels_test.dart`

**Interfaces (Produces):**

```dart
// insights_map_providers.dart
final siteMapAggregatesProvider = FutureProvider<List<SiteMapAggregate>>(...);
final siteMapCategoryCountsProvider =
    FutureProvider.family<Map<String, Map<String, int>>, SiteMapCategory>(...);
final siteJourneyPairsProvider = FutureProvider<List<SiteJourneyPair>>(...);
final offMapDiveIdsProvider = FutureProvider<List<String>>(...);
final siteMapSizeByProvider = StateProvider<SiteMapSizeBy>((_) => SiteMapSizeBy.dives);
final siteMapColorByProvider =
    StateProvider<SiteMapColorBy>((_) => const SiteMapColorNone());
final selectedMapSiteIdProvider = StateProvider<String?>((_) => null);
```

Each data provider follows `diverRoleDistributionProvider` in `my_role_providers.dart`: watch the repository, the current diver and `insightsFilterProvider`; `ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter))`; `retainFor(ref, const Duration(minutes: 5))`; `await awaitInsightsFilterCaches(ref)`. The category provider also watches `settingsProvider.select((s) => s.visibilityScales)`.

```dart
// insights_map_layer.dart
enum InsightsMapLayerGroup { yourDives }

abstract class InsightsMapLayer {
  const InsightsMapLayer();
  String get id;
  InsightsMapLayerGroup get group;
  bool get onByDefault;
  int get drawOrder;
  String title(AppLocalizations l10n);
  /// A flutter_map child. Watches its own providers.
  Widget buildMapLayer(BuildContext context);
  Widget? buildOptions(BuildContext context) => null;
  Widget? buildLegend(BuildContext context) => null;
}

// site_map_labels.dart
String siteMapSizeByLabel(SiteMapSizeBy s, AppLocalizations l10n);
String siteMapMeasureLabel(SiteMapMeasure m, AppLocalizations l10n);
String siteMapCategoryLabel(SiteMapCategory c, AppLocalizations l10n);
/// A measure's value in the diver's units ("42 m", "24 °C", "4.5").
String formatSiteMapMeasure(SiteMapMeasure m, double value, UnitFormatter units);
/// A size value: a dive count, or hours and minutes.
String formatSiteMapSize(SiteMapSizeBy s, double value, AppLocalizations l10n);
/// The display name of [key] within [category]; an unknown key shows as is,
/// the empty key as the "No data" string.
String siteMapKeyLabel(SiteMapCategory category, String key,
    AppLocalizations l10n, {Map<String, DiveTypeEntity>? typesById});
/// The colour of [key]: the gas hues for gas, the sequential ramp in band
/// order for the four visibility bands, otherwise categorical by rank.
Color siteMapKeyColor(SiteMapCategory category, String key, List<String> ranked);

// sites_layer.dart
class SitesLayer extends InsightsMapLayer {
  const SitesLayer();   // id 'sites', onByDefault true, drawOrder 30
}

// site_map_card.dart
class SiteMapCard extends ConsumerWidget {
  const SiteMapCard({super.key, required this.site});
  final SiteMapAggregate site;
}
```

Key labels reuse the existing formatters: `diveTypeLabel` for dive types, the labels behind the gas mix, entry method, water type and visibility cards (`distribution_labels.dart`, `condition_band_label.dart`), and the dive mode label used elsewhere in Insights. Find each by the card that shows that distribution.

Sites map layer: a `WorldWrappedMarkerClusterLayer`. Each `Marker` has `key: ValueKey(site.siteId)`; the cluster builder reads member site ids from `marker.key` and combines their `SiteMapValues` and key counts. `zoomToBoundsOnClick` stays on. A bubble is a `Semantics(button: true, label: ...)` around a circle of `bubbleRadius(...)` filled with the colour and ringed with `MapDataColors.outline`; a merged bubble adds a badge with the site count. Tapping a site bubble sets `selectedMapSiteIdProvider` (tapping the selected one clears it).

`SiteMapCard`: title is the site name with ellipsis; lines for the dive count and time underwater, and the value behind Color by (a measure's formatted value; for a category the top three keys with counts). `View dives` calls `openChartDives(context, ref, chart: l10n.insights_category_map_title, row: site.name, load: (repo, diverId, scope) => repo.getSiteMapDiveIds(siteId: site.siteId, diverId: diverId, filter: scope))`. `Open site` pushes `/sites/<id>`.

Legend block: colour section (measure name and one swatch per class with its range in diver units, or category name and one swatch per ranked key plus Other when keys were cut, plus a "No data" swatch when any site has none); size section (three circles for the largest, middle and smallest site with values). Omitted sections as the spec says.

- [ ] **Step 1: Write the failing tests** (`sites_layer_test.dart`, a `FlutterMap` harness with `siteMapAggregatesProvider` and `siteMapCategoryCountsProvider` overridden with fixed data):
  - one bubble per site at wide zoom spacing; a bubble's `Semantics` label holds the site name and dive count
  - Size by Dives: the 9-dive site's bubble is wider than the 1-dive site's; Same size: equal widths; Time with every runtime 0: all at `2 * kSiteBubbleMinRadius`
  - Color by a measure: sites in different classes get different fills from `MapDataColors.sequential`; a site with no value gets `MapDataColors.noData`
  - Color by a category: a site with `{'': 37, 'shore': 3}` is coloured as `shore`, not `noData`
  - two sites at identical coordinates merge into one bubble whose label says 2 sites and whose dive total is the sum
  - tapping a bubble sets `selectedMapSiteIdProvider`; tapping it again clears it
  - legend: measure choice shows the measure name and class ranges in feet when the settings use imperial depth; category choice shows key labels; One color shows no colour section; Same size shows no size section; all-null measure shows only "No data"
  - card: shows name, "9 dives", the measure value; `View dives` calls the fake repository's `getSiteMapDiveIds` with the site id (repository faked by `extends InsightsRepository`, as `recording_insights_repository.dart` does)
  - labels (`site_map_labels_test.dart`): an unknown dive type id and an unknown category key return the raw key, the empty key returns "No data"; gas keys map to the three `AppColors` hues; visibility bands map to the ramp in order
- [ ] **Step 2: Run** both test files. Expected: fail to compile.
- [ ] **Step 3: Implement** the files.
- [ ] **Step 4: Run** both test files. Expected: all pass.
- [ ] **Step 5: Commit** `feat(insights): Sites map layer with size and color choices`.

### Task 10: Density and Journey layers, catalogue

**Files:**
- Create: `presentation/map/layers/density_layer.dart`, `journey_layer.dart`, `presentation/map/insights_map_catalogue.dart`
- Test: `test/features/insights/presentation/map/insights_map_catalogue_test.dart`, `density_journey_layers_test.dart`

**Interfaces (Produces):**

```dart
class DensityLayer extends InsightsMapLayer { const DensityLayer(); } // 'density', off, drawOrder 10
class JourneyLayer extends InsightsMapLayer { const JourneyLayer(); } // 'journey', off, drawOrder 20

const List<InsightsMapLayer> kInsightsMapLayers = [
  SitesLayer(), DensityLayer(), JourneyLayer(),   // panel order
];
final enabledInsightsMapLayersProvider = StateProvider<Set<String>>(
  (_) => {for (final l in kInsightsMapLayers) if (l.onByDefault) l.id});
/// The enabled layers, lowest drawOrder first.
List<InsightsMapLayer> enabledLayersInDrawOrder(Set<String> enabled);

/// Line width for a pair travelled [trips] times when the busiest pair was
/// travelled [maxTrips] times: 2 when maxTrips <= 1, otherwise
/// 1.5 + 4.5 * sqrt((trips - 1) / (maxTrips - 1)).
double journeyLineWidth(int trips, int maxTrips);
/// Opacity for the pair at [index] of [count], oldest first: 0.9 when
/// count <= 1, otherwise 0.25 + 0.65 * index / (count - 1).
double journeyLineOpacity(int index, int count);
```

`SiteJourneyPair.lastTravelled` is built with
`DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true)`; it is used for
ordering only.

Density: `HeatMapLayer(points: [HeatMapPoint(location, weight: diveCount)], radius: 60, opacity: 0.55)` from `siteMapAggregatesProvider`. Journey: one stock `PolylineLayer` (leave `drawInSingleWorld` at its default so lines cross the date line the short way and repeat in every world copy), coloured from `MapTrackColors`/`MapTrackStyle` so it matches other lines on maps.

- [ ] **Step 1: Write the failing tests:**
  - catalogue: ids are unique; every layer's `title` is non-empty in English; the default enabled set is `{'sites'}`; `enabledLayersInDrawOrder({'sites','density','journey'})` is density, journey, sites
  - `journeyLineWidth(1, 1) == 2`, `journeyLineWidth(1, 9) == 1.5`, `journeyLineWidth(3, 9) == 3.75`, `journeyLineWidth(9, 9) == 6`; `journeyLineOpacity(0, 3) == 0.25`, `journeyLineOpacity(1, 3) == 0.575`, `journeyLineOpacity(2, 3) == 0.9`, `journeyLineOpacity(0, 1) == 0.9`
  - Density layer builds a `HeatMapLayer` with one point per site weighted by dive count, and nothing when there are no sites
  - Journey layer builds a `PolylineLayer` with one polyline per pair; a pair from longitude 179 to -179 has `drawInSingleWorld == false`
  - both legends render their strings
- [ ] **Step 2: Run** both test files. Expected: fail to compile.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** both test files. Expected: all pass.
- [ ] **Step 5: Commit** `feat(insights): density and journey map layers and the layer catalogue`.

### Task 11: Panel, legend and page

**Files:**
- Create: `presentation/map/insights_map_panel.dart`, `insights_map_legend.dart`, `presentation/pages/insights_map_page.dart`
- Test: `test/features/insights/presentation/pages/insights_map_page_test.dart`

**Interfaces (Produces):**

```dart
class InsightsMapPanel extends ConsumerWidget { const InsightsMapPanel({super.key}); }
class InsightsMapLegend extends ConsumerWidget { const InsightsMapLegend({super.key}); }

class InsightsMapPage extends ConsumerStatefulWidget {
  const InsightsMapPage({super.key, this.embedded = false});
  final bool embedded;
}

/// Map pane width at and above which the panel docks beside the map.
const double kInsightsMapDockWidth = 840;
const double kInsightsMapPanelWidth = 280;
```

Panel: a title row with a close button; section "Your dives" with a `SwitchListTile` per catalogue layer (key `insights_map_layer_<id>`) and, under an enabled layer, its `buildOptions`; then the `maps_layers_basemap` heading with `BasemapRadioList`, and the `maps_layers_chartOverlays` heading with `ChartOverlaySwitches(dense: true)`. The panel scrolls.

Page layout, decided by a `LayoutBuilder` on the page's own width:

- width >= `kInsightsMapDockWidth`: `Row[Expanded(map stack), panel (280 wide) when open]`; panel open by default.
- narrower: the map stack with the panel as a bottom panel over the lower part of the map (height the smaller of 45% of the page and 360) when open; closed by default. It is toggled by the Layers button and its close button; it is not draggable.

Panel-open state is a `bool?` in the page's `State` (null means "use the default for this width").

Map stack: `TrackpadZoomMap` > `FlutterMap` (options as `DiveActivityMapPage`: world constraint, rotatable, zoom 2 to 18, `initialCameraFit: MapCameraAnimator.fitAllCameraFit(points)`, `onTap` clears the selected site) with children `SubmersionMapLayers(overlays: MapOverlayScope.all)`, each enabled layer's `buildMapLayer` in draw order, `MapAttribution`. Over it: `MapCornerControls(controller:, layersButton: <round Layers toggle with show/hide tooltip>, onFitAll:)` top right; the off-map `ActionChip` top left (hidden at 0; tap calls `openChartDives` with `getOffMapDiveIds`); `InsightsMapLegend` bottom left; `SiteMapCard` bottom centre when a site is selected and still in the data; the empty-state card when there are no aggregates.

Camera: `ref.listen(insightsFilterProvider, ...)` clears the selected site and sets a flag; when the aggregates next resolve with that flag set, call `fitAll`. The first fit is `initialCameraFit`.

Not embedded: a `Scaffold` with an app bar titled `insights_category_map_title`, `InsightsFilterAction`, and a body of `Column[InsightsFilterBar, Expanded(content)]` (the map does not scroll, so it takes the `Expanded` directly). Embedded: the content alone, in a `SizedBox.expand`.

- [ ] **Step 1: Write the failing tests** (providers overridden with fixed data; a helper `pumpAt(Size)`):
  - at 1400 x 900 embedded in an 1000-wide box: the panel is visible beside the map without tapping; the Layers button hides it and shows it again
  - at 390 x 844 not embedded: the panel is not visible; tapping Layers shows it over the bottom of the map; its close button hides it; the app bar title is "Map" and the filter action is present
  - the panel lists Sites, Dive density and Journey lines with Sites on; turning on Dive density adds a `HeatMapLayer` and its legend block; turning Sites off removes the bubbles and its legend block
  - Size by and Color by rows appear only while Sites is on; choosing "Deepest depth" changes the legend heading
  - the panel holds the basemap rows and the three overlay switches; there is no `MapLayersButton` on the page
  - the chip shows "3 dives aren't on the map" for three ids and is absent for none; tapping it calls the fake repository's `getOffMapDiveIds`
  - with no aggregates: the empty-state title and body show, and the chip still shows when there are off-map dives
  - selecting a site shows `SiteMapCard`; changing `insightsFilterProvider` removes it
  - a 2,000-site fixture pumps without exception and builds fewer than 300 bubble widgets at world zoom
  - a site name of 120 characters does not overflow the card at 390 wide (measure the title's render width against the card's)
- [ ] **Step 2: Run** the test file. Expected: fails to compile.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the test file and `flutter test test/architecture/map_style_switcher_adoption_test.dart`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(insights): the Insights map page with its layers panel and legend`.

### Task 12: Wiring

**Files:**
- Modify: `insights_list_content.dart` (category `map`, third, after `connections`; icon `Icons.map_outlined`), `insights_page.dart` (`case 'map'`), `app_router.dart` (`GoRoute(path: 'map', name: 'insightsMap', ...)`), `lib/shared/widgets/nav/nav_shortcuts.dart` (`_insightsPage('map', Icons.map_outlined, ...)`), `lib/core/router/nav_shortcut_pages.dart` (`'insights-map'`)
- Test: add to `test/features/insights/presentation/widgets/insights_connections_category_test.dart` or a new `insights_map_category_test.dart`; update `test/shared/widgets/nav/nav_shortcuts_test.dart` (count 41 to 42) and whatever else in the nav tests lists Insights pages

- [ ] **Step 1: Write the failing tests:** the first three category ids are `overview`, `connections`, `map`; the `map` category's `location` is `/insights/map`; selecting it on desktop builds `InsightsMapPage` with `embedded: true`; `/insights/map` routes to `InsightsMapPage`; `kNavShortcuts` and `kNavShortcutPages` both hold `insights-map`.
- [ ] **Step 2: Run** the touched test files. Expected: the new cases fail.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the touched test files plus `test/core/router/nav_shortcut_pages_test.dart`. Expected: all pass.
- [ ] **Step 5: Commit** `feat(insights): add the Map category, route and nav shortcut`.

### Task 13: Verification

- [ ] **Step 1:** `dart format .` then `flutter analyze`. Expected: no issues.
- [ ] **Step 2:** Run every test file this plan created or changed, by path, in one command. Expected: all pass.
- [ ] **Step 3:** Read the spec's Goals, Edges and Testing sections against the code; fix any gap as its own commit.
- [ ] **Step 4:** Capture the after screenshots (phone and desktop width; Sites by depth with journey lines; density; the phone panel open; the empty state).
