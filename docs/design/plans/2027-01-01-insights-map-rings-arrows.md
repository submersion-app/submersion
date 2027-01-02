# Insights map step 5 (rings and arrows) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans (inline, chosen by the build-feature workflow) to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add four layers to the Insights map (Seasons, Buddies, Current, Wind), all off by default in "Your dives", plus the dive editor's Current Direction hint (issue #6412, part of #5870).

**Architecture:** Each layer is one `InsightsMapLayer` in `kInsightsMapLayers` with its own read, provider, legend, options and card. What the four share is one widget, `SiteAnchoredLayer`: one cluster layer holding one marker per site the Sites layer draws, merged exactly as the Sites layer merges, each marker painting the bands of whichever of the four are on. Each layer gives that widget a `SiteAnchoredSource`, which turns its data for one site (or a merged mark's sites) into a `SiteMarkPart` that paints and hit-tests itself. Pure rules live in `domain/map/` and are tested without a database.

**Tech Stack:** Flutter, Riverpod 3 (legacy `StateProvider`), Drift `customSelect`, flutter_map 8, flutter_map_marker_cluster 8.2.2, latlong2.

**Spec:** `docs/design/specs/2027-01-01-insights-map-rings-arrows-design.md` (steps 1 to 4: `2026-12-18-insights-map-design.md`, `2026-12-29-insights-map-places-design.md` and its "Settled in review" section).

## As built

This plan is the record of how the work was laid out, not a description of
the code. Where the two differ the code and the spec are right; the spec's
"Settled while building" list gives the reasons. What changed from the
text below:

- **Shared pieces.** The cards, frame points and legend swatches the four
  layers share are in `site_mark_card.dart`. Current and Wind are one
  `ArrowSource` and one set of legend, notes and card, driven by
  `ArrowLayerKind`; there is no `CurrentSource` or `WindSource`.
- **Lanes.** `kSiteArrowLane` is 5, not 4, and the round marks of Current
  and Wind sit 7 px to either side of the top.
- **Centre dot.** It belongs to the innermost layer with something to draw
  at that site, not to the innermost layer that is on.
- **Buddy picker.** A searchable dialog (`buddy_choice_dialog.dart`), not a
  `DropdownMenu`.
- **"No current recorded"** and "no wind recorded" count dives off the map
  too.
- **The editor hint** is a `FormCaption`, the card's own pattern.
  `FormRow` and `EnumPickerRow` are unchanged, and the bulk editor, which
  shows no captions on its fields, has none.
- **Tests.** The diver guard cases run for all four providers from
  `map_diver_guard_cases.dart`, and the page tests are in
  `insights_map_page_rings_test.dart`.

## Global Constraints

- **In scope** means `_diveFilter(filter, alias: 'd')` plus `AND d.diver_id = ?` when a diver is given, with the dive's site joined under `_siteOnMapSql('s')`, exactly as `getSiteMapAggregates` builds it. Parameters follow the SQL text; never mix positional `?` with `?1`.
- **Census:** every member of `insights_repository_map_rings.dart` whose SQL names `FROM dives` or `JOIN dives` contains `_diveFilter(`. The file is added to `_censusFiles` in `test/core/database/dive_stats_scope_census_test.dart`.
- **The diver id** is `currentDiverIdProvider` (the id the Sites layer reads with). Every result is stamped with it and shown only through its `...ShownProvider`. Marks, legends, cards, options and `watchFramePoints` read the shown provider, never the raw one.
- Providers follow `insights_map_safety_providers.dart`: watch `insightsRepositoryProvider`, `currentDiverIdProvider`, `insightsFilterProvider`; `ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter))` (it already ticks on `dives`, `dive_buddies`, `buddies` and `dive_sites`; no new change stream); `retainFor(ref, const Duration(minutes: 5))`; `await awaitInsightsFilterCaches(ref)`.
- A layer that is off watches nothing: every `ref.watch` of a layer's data lives in a widget that layer builds, in its source's `watchPart`, or in `watchFramePoints`.
- All four layers: `group => InsightsMapLayerGroup.yourDives`, `onByDefault => false`. Ids and draw orders: `seasons` 25, `buddies` 26, `current` 27, `wind` 29.
- Markers on this map turn with the map (no layer sets `Marker.rotate`). So an arrow painted at its bearing turns with the map by itself, and what must stay upright (the month ring, the round mark) is painted at minus the map's rotation.
- Whatever a layer's legend says while it draws nothing, its `buildOptions` says in the same words through `mapOptionNotes` (key `insights_map_<id>Notes`). Current and Wind always show their "which way an arrow points" sentence there.
- Units through `unitFormatterProvider` (`formatWindSpeed`). Colours from `MapDataColors`, spacing from `Spacing`, type from the theme; no literals (`docs/developer/ui-conventions.md`). Month names from `DateFormat.MMMM(locale)`.
- Strings in all 12 ARB files (ar, de, en, es, fr, he, hu, it, ja, nl, pt, zh), map keys inserted after the last `insights_map_` key in each, then `flutter gen-l10n`. Arabic plurals carry zero, one, two, few, many, other. French and Portuguese singular branches use `{count}`. A value of two or more words equal to English needs an entry in `test/l10n/kept_english_values.dart`.
- No em-dashes anywhere. No file over 800 lines; a layer past about 400 splits its card or legend into a file beside it. Tests restore any global state they set in `addTearDown`. No test depends on the machine's time zone (CI runs in Australia/Sydney).
- Run only the test files a task names, by path, each background run wrapped in `timeout 900`. Never `--build-filter`.
- Commit after each task: `feat(insights): <task summary>`. No attribution lines. Stage explicit paths. `test/_pr_shots/` is never staged.

## Review Focus

1. **Stored text this build does not know.** A `current_direction`, `current_strength` or `wind_direction` written by a newer build, or in another casing (`NorthEast`): never an arrow, never thrown on. With a known strength or a speed it is "strength only" or "speed only"; otherwise "not recorded". (Task 3 tests `a direction this build does not know is no heading` and `an unknown direction with a strength is strength only`.)
2. **The active diver changes and the new read fails.** The shown provider yields an error, never the previous diver's rings, and the picked buddy is gone. (Task 5 tests `after a diver switch the held result is not shown`, `a failed read after a switch shows the error, not the old data` and `the picked buddy is cleared by a diver switch`.)
3. **Two headings with the same count, or merged sites that point opposite ways.** Two arrows, north first by the clockwise rule; counts never cancel and the order never depends on row order. (Task 3 tests `a tie goes clockwise from north` and `merged sites keep both headings`.)
4. **A dive at 23:30 on the last day of a month.** Its month is the wall clock's, as the Seasonal chart decodes it, whatever time zone the tests or the device run in. (Task 4 test `a month matches getDivesBySeason for the same dives`.)
5. **The picked buddy leaves the data while their card is open** (the filter changes). The card closes, the ring is split by buddy again and the picker reads "All buddies". (Task 9 test `a picked buddy the filter removes falls back to all buddies and closes the card`.)

---

### Task 0: Before screenshots

**Files:** Create (never committed, deleted in Task 13): `test/_pr_shots/insights_map_rings_shots_test.dart`

- [x] **Step 1:** A throwaway golden test pumps `InsightsMapPage(embedded: true)` with `mapPageOverrides()` and the dive page's `DiveEnvironmentCardEditor`, under the app's own theme, with Roboto and MaterialIcons loaded from the SDK, at 1400x900 and 390x844 (devicePixelRatio 2), light and dark, named by `--dart-define=STAGE=before|after`. Headless, under plain `flutter test`.
- [x] **Step 2:** Run with `--update-goldens --dart-define=STAGE=before`. The six PNGs (`01-map-panel-before*`, `02-dive-editor-before*`) are in the scratchpad.

---

### Task 1: Strings and colours

**Files:**
- Modify: `lib/l10n/arb/app_*.arb` (12), generated `lib/l10n/arb/app_localizations*.dart`
- Modify: `lib/core/theme/map_data_colors.dart`, `test/core/theme/map_data_colors_test.dart`
- Modify (if a kept-English value is needed): `test/l10n/kept_english_values.dart`

**Interfaces (produces):**

`MapDataColors` gains, each of the four hues also in `layerHues` under the same name:

| Name | Value | Contrast on white |
| --- | --- | --- |
| `seasonsTones` (list, light to dark) | `0xFF4A8F89`, `0xFF2F7F78`, `0xFF1C635D`, `0xFF0B4640` | 3.8, 4.7, 7.0, 10.7 |
| `seasons` | `seasonsTones.last` (`0xFF0B4640`) | 10.7 |
| `buddies` | `0xFF5E35B1` | 8.0 |
| `current` | `0xFF0277BD` | 4.8 |
| `wind` | `0xFF546E7A` | 5.4 |

English strings ("plural" means one and other forms on `count: int`):

| Key | English |
| --- | --- |
| `insights_map_layer_seasons` | Seasons |
| `insights_map_layer_buddies` | Buddies |
| `insights_map_layer_current` | Current |
| `insights_map_layer_wind` | Wind |
| `insights_map_card_labelValue` (label, value: String) | {label}: {value} |
| `insights_map_seasons_legendRing` | January at the top, clockwise |
| `insights_map_seasons_legendStrength` | Fewer to more dives, of each site's busiest month |
| `insights_map_seasons_cardSummary` (dives: String, plural) | {dives} in {count} month / {dives} in {count} months |
| `insights_map_seasons_cardBusiest` (month, dives: String) | Busiest: {month}, {dives} |
| `insights_map_buddies_option` | Buddy |
| `insights_map_buddies_all` | All buddies |
| `insights_map_buddies_noneToPick` | No buddies in this view |
| `insights_map_buddies_others` | Others |
| `insights_map_buddies_noLinked` | No linked buddy |
| `insights_map_buddies_legendShare` | Share of each site's dives |
| `insights_map_buddies_legendTextOnly` (plural) | {count} dive names a buddy only in text / {count} dives name a buddy only in text |
| `insights_map_buddies_legendOffMap` (plural) | {count} dive with a buddy has no site on the map / {count} dives with a buddy have no site on the map |
| `insights_map_buddies_cardNoLinked` (plural) | {count} dive with no linked buddy / {count} dives with no linked buddy |
| `insights_map_buddies_cardShare` (count, total: int, name: String; plural on total) | {count} of {total} dive with {name} / {count} of {total} dives with {name} |
| `insights_map_arrows_legendNoSingle` | No single direction |
| `insights_map_arrows_legendUpToTwo` | Up to two directions per site. Tap an arrow for all of them. |
| `insights_map_current_legendPoints` | Arrows point the way the water flows |
| `insights_map_current_legendNotRecorded` (plural) | {count} dive in this view has no current recorded / {count} dives in this view have no current recorded |
| `insights_map_current_legendOffMap` (plural) | Current on {count} dive with no site on the map isn't drawn / Current on {count} dives with no site on the map isn't drawn |
| `insights_map_current_cardRecorded` (count, total: int; plural on total) | Current recorded on {count} of {total} dive / Current recorded on {count} of {total} dives |
| `insights_map_current_cardMostlyLight`, `..MostlyModerate`, `..MostlyStrong` (dives: String) | {dives}, mostly light / moderate / strong |
| `insights_map_current_cardStrengthUnknown` (dives: String) | {dives}, strength not recorded |
| `insights_map_current_strengthOnly` | Strength only |
| `insights_map_wind_legendPoints` | Arrows point the way the wind blows. A north wind points south. |
| `insights_map_wind_legendNotRecorded` (plural) | {count} dive in this view has no wind recorded / {count} dives in this view have no wind recorded |
| `insights_map_wind_legendOffMap` (plural) | Wind on {count} dive with no site on the map isn't drawn / Wind on {count} dives with no site on the map isn't drawn |
| `insights_map_wind_cardRecorded` (count, total: int; plural on total) | Wind recorded on {count} of {total} dive / Wind recorded on {count} of {total} dives |
| `insights_map_wind_cardAverage` (dives, speed: String) | {dives}, {speed} on average |
| `insights_map_wind_cardSpeedUnknown` (dives: String) | {dives}, speed not recorded |
| `insights_map_wind_calm` | Calm |
| `insights_map_wind_speedOnly` | Speed only |
| `insights_map_wind_stepBelow` (speed: String) | Below {speed} |
| `insights_map_wind_stepBetween` (from, to: String) | {from} to below {to} |
| `insights_map_wind_stepFrom` (speed: String) | {speed} or more |
| `diveLog_edit_hint_currentDirection` (beside `diveLog_edit_label_currentDirection`) | The way the water flows |

Reused as they are: `insights_map_card_dives`, `insights_map_cluster_sites`, `insights_map_legend_none`, `insights_map_legend_labelCount`, `insights_map_semantics_mark`, `insights_chart_viewDives`, `speciesMap_card_openSite`, `enum_currentDirection_*`, the current strength names (`localizedName`).

- [x] **Step 1: Failing test.** In `map_data_colors_test.dart` change the pins to `hasLength(23)` and `hasLength(24)`, and add `the season tones run light to dark and each stands out from the outline` (four tones, each at least 3.0 against `MapDataColors.outline`, contrast strictly rising, the last equal to `MapDataColors.seasons`). Run `flutter test test/core/theme/map_data_colors_test.dart`. Expected: FAIL on the lengths.
- [x] **Step 2:** Add the tones, the four hues and their `layerHues` entries. Run the test. Expected: PASS.
- [x] **Step 3:** Add the strings to all 12 ARB files with a Python script (`python3.14`, UTF-8, `newline=''`), every locale translated, every plural with the forms its language needs. Run `flutter gen-l10n`.
- [x] **Step 4:** Run `flutter test test/l10n/arb_parity_test.dart test/l10n/untranslated_english_values_test.dart test/l10n/arb_no_duplicate_keys_test.dart test/l10n/arabic_plural_categories_test.dart test/l10n/plural_singular_interpolates_argument_test.dart test/l10n/plural_zero_count_test.dart test/l10n/arb_diacritics_test.dart test/l10n/german_informal_address_test.dart`. Expected: PASS. Then `flutter analyze lib/core/theme lib/l10n`. Expected: no issues.
- [x] **Step 5:** Commit `feat(insights): strings and colours for the map's rings and arrows`.

---

### Task 2: Ring rules (Seasons and Buddies)

**Files:**
- Create: `lib/features/insights/domain/map/map_ring_records.dart`
- Test: `test/features/insights/domain/map/map_ring_records_test.dart`

**Interfaces (produces):**

```dart
/// Each site's dives by month, January first (12 counts), read for [diverId].
@immutable class MapSeasons {
  const MapSeasons({required this.diverId, required this.bySite});
  final String? diverId;
  final Map<String, List<int>> bySite;
}
List<int> addMonths(Iterable<List<int>> months);   // 12 sums; none gives 12 zeros
int busiestMonthIndex(List<int> months);            // first index of the maximum; -1 when all zero
int monthsWithDives(List<int> months);
/// 0 for a month with no dives, else 1..4: (4 * dives / busiest).ceil().
int monthStep(int dives, int busiest);

@immutable class MapBuddy { const MapBuddy({required this.id, required this.label, required this.dives}); ... }
/// One site's buddy counts. [byBuddy] holds named buddies only. [unnamed] is
/// the dives whose only counted buddies are excluded from rankings.
/// [noBuddy] is the dives with no counted buddy. [dives] is the site's dives.
@immutable class MapBuddySite {
  const MapBuddySite({this.byBuddy = const {}, this.unnamed = 0, this.noBuddy = 0, required this.dives});
  static MapBuddySite combine(Iterable<MapBuddySite> sites);   // every count added
}
@immutable class MapBuddies {
  const MapBuddies({required this.diverId, required this.buddies, required this.bySite,
      this.textOnlyDives = 0, this.offMapDives = 0});
  final List<MapBuddy> buddies;          // as rankBuddies orders them
  List<String> get colouredIds;          // the first 7 ids
}
/// Named buddies by their dives on the map: most first, ties by label, then id.
List<MapBuddy> rankBuddies(Map<String, String> labels, Iterable<MapBuddySite> sites);

enum MapBuddyArcKind { buddy, others, noBuddy }
/// [start] and [sweep] are fractions of a turn, clockwise from the top.
@immutable class MapBuddyArc { kind, colourIndex (0..6, buddy only), buddyId, count, start, sweep }
/// Coloured buddies in rank order, then Others (uncoloured named buddies plus
/// [MapBuddySite.unnamed]), then noBuddy. Zero counts are left out; sweeps add to 1.
List<MapBuddyArc> buddyArcs(MapBuddySite site, List<String> colouredIds);
/// Dives with [buddyId] over the site's dives; null when the site has none.
double? buddyShare(MapBuddySite site, String buddyId);
```

- [x] **Step 1: Failing tests** (`map_ring_records_test.dart`):
  - `months add`: `addMonths([[1,0,...],[2,3,0,...]])` is `[3,3,0,...]`; `addMonths([])` is twelve zeros.
  - `a month steps against the site's own busiest`: with busiest 22, `monthStep(0, 22)` 0, `(1, 22)` 1, `(6, 22)` 2, `(11, 22)` 2, `(12, 22)` 3, `(22, 22)` 4; `monthStep(1, 1)` 4.
  - `a site with one month`: `busiestMonthIndex` is that index, `monthsWithDives` 1; all zeros gives -1 and 0.
  - `buddies rank by dives, then label, then id`: sites holding a:5, b:5, c:9 with labels a "Kim", b "Alex", c "Sam" rank c, b, a; two buddies labelled "Kim" with equal dives order by id.
  - `only the first seven are coloured`: nine ranked buddies give seven `colouredIds`.
  - `arcs are shares of all the links`: site `byBuddy {a: 6, b: 2}`, `unnamed 1`, `noBuddy 1`, coloured `[a]` gives buddy a sweep 0.6 start 0, others count 3 sweep 0.3 start 0.6, noBuddy sweep 0.1 start 0.9.
  - `a dive under two buddies lengthens both arcs`: `byBuddy {a: 4, b: 4}`, `dives 4` gives two arcs of 0.5.
  - `a site whose dives all have no buddy is one full pale arc`.
  - `the one-buddy share is of the site's dives`: `byBuddy {a: 30}`, `dives 120` gives 0.25; a buddy not at the site gives null.
  - `combining adds every count`.
- [x] **Step 2:** Run `flutter test test/features/insights/domain/map/map_ring_records_test.dart`. Expected: FAIL (file missing).
- [x] **Step 3:** Implement the file. Classes are immutable with `==` and `hashCode` (marks select on them).
- [x] **Step 4:** Run the test. Expected: PASS.
- [x] **Step 5:** Commit `feat(insights): month and buddy ring rules for the map`.

---

### Task 3: Arrow rules (Current and Wind)

**Files:**
- Create: `lib/features/insights/domain/map/map_arrow_records.dart`
- Test: `test/features/insights/domain/map/map_arrow_records_test.dart`

**Interfaces (produces):**

```dart
/// The eight compass points, clockwise from north.
const List<CurrentDirection> kCompassPoints;
double compassBearing(CurrentDirection point);      // degrees clockwise from north, 45 apart
double downwindBearing(double bearing);             // (bearing + 180) % 360

enum MapReadingKind { heading, none, variable, magnitudeOnly, notRecorded }
({MapReadingKind kind, CurrentDirection? point}) classifyCurrent(String? direction, String? strength);
({MapReadingKind kind, CurrentDirection? point}) classifyWind(String? direction, {required bool hasSpeed});

@immutable class MapHeadingTally {
  const MapHeadingTally({required this.dives, this.strengths = const {}, this.speedSum = 0, this.speedDives = 0});
  final Map<CurrentStrength, int> strengths;        // light, moderate and strong only
}
@immutable class MapArrowTally {
  const MapArrowTally({this.headings = const {}, this.none = 0, this.variable = 0,
      this.magnitudeOnly = 0, this.notRecorded = 0});
  final Map<CurrentDirection, MapHeadingTally> headings;
  int get recorded;        // heading dives + none + variable + magnitudeOnly
  int get dives;           // recorded + notRecorded
  bool get hasRoundMark;   // no heading, and none + variable + magnitudeOnly > 0
  bool get drawsMark;      // headings.isNotEmpty || hasRoundMark
  static MapArrowTally combine(Iterable<MapArrowTally> tallies);
}
class MapArrowTallyBuilder {
  void addCurrent(String? direction, String? strength, int dives);
  void addWind(String? direction, {required int dives, required double speedSum, required int speedDives});
  MapArrowTally build();
}
/// One or two headings: the most common, then the next when it holds at
/// least a quarter of the dives with a heading. Ties go clockwise from north.
List<CurrentDirection> arrowHeadings(MapArrowTally tally);
CurrentStrength? typicalStrength(MapHeadingTally heading);   // ties to the stronger; null with none recorded
int strengthStep(CurrentStrength? strength);                 // null or light 0, moderate 1, strong 2
double? meanSpeed(MapHeadingTally heading);                  // m/s; null with no speed
/// m/s: from 5.5 is above a gentle breeze (Beaufort 3), from 10.8 above a fresh breeze (Beaufort 5).
const List<double> kWindStepBounds = [5.5, 10.8];
int windStep(double? mean);                                  // null or under 5.5: 0; under 10.8: 1; else 2

/// The readings by site for [diverId], and [offMap]: the readings on dives
/// in scope with no site on the map, added together.
@immutable class MapArrows {
  const MapArrows({required this.diverId, required this.bySite, this.offMap = const MapArrowTally()});
  int get notRecorded;     // over the sites
}
```

Classification. Current: a direction that is a compass point is a heading whatever the strength; `none` is none; `variable` is variable; no direction, or one this build does not know, with strength `light`, `moderate` or `strong` is magnitudeOnly, with strength `none` is none, else notRecorded. Wind: a compass point is a heading; `none` is none (calm); `variable` is variable; no or unknown direction with a speed is magnitudeOnly, else notRecorded. Names are matched exactly as stored (`parseStoredEnum`).

- [x] **Step 1: Failing tests** (`map_arrow_records_test.dart`):
  - `each current reading`: `('northEast', 'moderate')` heading northEast; `('none', null)` none; `(null, 'none')` none; `('variable', 'strong')` variable; `(null, 'light')` magnitudeOnly; `(null, null)` notRecorded.
  - `a direction this build does not know is no heading`: `('upwelling', null)` and `('NorthEast', null)` are notRecorded.
  - `an unknown direction with a strength is strength only`: `('upwelling', 'strong')` magnitudeOnly.
  - `each wind reading`: `('north', hasSpeed: false)` heading; `('none', hasSpeed: true)` none; `(null, hasSpeed: true)` magnitudeOnly; `(null, hasSpeed: false)` notRecorded.
  - `a wind row splits speed only from not recorded`: `addWind(null, dives: 5, speedSum: 12, speedDives: 2)` gives magnitudeOnly 2, notRecorded 3.
  - `one heading draws one arrow`.
  - `the second arrow needs a quarter of the dives with a heading`: north 30 with east 10 gives `[north, east]`; north 31 with east 10 gives `[north]`.
  - `a tie goes clockwise from north`: south 5 with northEast 5 gives `[northEast, south]`; a three-way tie of west, east, north gives `[north, east]`.
  - `merged sites keep both headings`: combining a site of north 4 with a site of south 4 gives `[north, south]`, each 4 dives.
  - `typical strength ties go to the stronger`: light 2, strong 2 gives strong; empty gives null; `strengthStep` of null, light, moderate, strong is 0, 0, 1, 2.
  - `mean speed over merged sites weighs by dives`: (sum 10, 2 dives) with (sum 50, 3 dives) is 12.0; no speed gives null.
  - `wind steps at the Beaufort bounds`: 5.4 is 0, 5.5 is 1, 10.7 is 1, 10.8 is 2, null is 0.
  - `the downwind turn`: 0 gives 180, 270 gives 90, 315 gives 135.
  - `the round mark`: only none and variable dives has it; one heading removes it; nothing recorded draws no mark.
- [x] **Step 2:** Run `flutter test test/features/insights/domain/map/map_arrow_records_test.dart`. Expected: FAIL.
- [x] **Step 3:** Implement the file.
- [x] **Step 4:** Run the test. Expected: PASS.
- [x] **Step 5:** Commit `feat(insights): current and wind arrow rules for the map`.

---

### Task 4: Reads

**Files:**
- Create: `lib/features/insights/data/repositories/insights_repository_map_rings.dart` (part of `insights_repository.dart`; add the `part` line and any import the part needs)
- Modify: `test/features/insights/data/repositories/map_test_seed.dart` (`dive` gains `currentDirection`, `currentStrength`, `windDirection`, `windSpeed`, `buddyText`; new `Future<String> buddy({String name, String? suffix, bool excluded = false, String? diverId})` and `Future<void> diveBuddy(String diveId, String buddyId, {String? role})`)
- Modify: `test/core/database/dive_stats_scope_census_test.dart` (`_censusFiles`)
- Test: `test/features/insights/data/repositories/insights_repository_map_rings_test.dart`, `insights_repository_map_rings_scale_test.dart`

**Interfaces (consumes Tasks 2 and 3; produces), on `extension InsightsRepositoryMapRings on InsightsRepository`:**

```dart
Future<Map<String, List<int>>> getMapSiteMonths({String? diverId, DiveFilterState filter});
Future<MapBuddies> getMapBuddies({String? diverId, DiveFilterState filter});   // stamped with diverId
Future<MapArrows> getMapCurrents({String? diverId, DiveFilterState filter});   // stamped
Future<MapArrows> getMapWinds({String? diverId, DiveFilterState filter});      // stamped
Future<List<String>> getMapSitesDiveIds({required List<String> siteIds, String? diverId, DiveFilterState filter});
Future<List<String>> getMapBuddyDiveIds({required List<String> siteIds, required String buddyId, String? diverId, DiveFilterState filter});
Future<List<String>> getMapCurrentDiveIds({required List<String> siteIds, String? diverId, DiveFilterState filter});
Future<List<String>> getMapWindDiveIds({required List<String> siteIds, String? diverId, DiveFilterState filter});
```

How each is read:

- **Months:** `GROUP BY s.id, month` with the month exactly as `getDivesBySeason` decodes it: `CAST(strftime('%m', d.dive_date_time / 1000, 'unixepoch') AS INTEGER)`.
- **Buddies, three queries.** (1) Named rows: `dive_buddies db JOIN buddies b` under `b.excluded_from_rankings = 0 AND ${buddyLinkCountsSql('db')}`, `COUNT(DISTINCT db.dive_id)` per site and buddy, with `b.name` and `b.name_suffix` for `buddyLabel`. (2) Per site: the site's dives, the dives with no counted link (`NOT EXISTS` under `buddyLinkCountsSql`), and the dives with a counted link but none to a buddy with `excluded_from_rankings = 0` (the unnamed count). (3) For the dives in (2) with no counted link and a non-blank `d.buddy`: `NULLIF(TRIM(d.buddy), '')` and the linked names joined by `linkedNamesSeparator`, as `soloVsBuddyColumnsSql` selects them; `textOnlyDives` is the rows where `LegacyNameParser.namesSomeoneBeside(text, linked)` holds. `offMapDives` is `COUNT(DISTINCT d.id)` of dives in scope (no site join) with a counted link whose site is missing or fails `_siteOnMapSql`. `buddies` comes from `rankBuddies`.
- **Currents:** `GROUP BY s.id, d.current_direction, d.current_strength` with no filter on the two columns, fed to `MapArrowTallyBuilder.addCurrent`; a second query groups the dives in scope with no site on the map the same way into `offMap`.
- **Winds:** `GROUP BY s.id, d.wind_direction` selecting `COUNT(*)`, `SUM(d.wind_speed)`, `COUNT(d.wind_speed)`; the off-map query likewise.
- **Id loaders** go through `_diveIds`, newest first. "With a reading" in SQL is the Dart rule exactly: current `d.current_direction IN (<the ten names>) OR d.current_strength IN (<the four names>)`; wind `d.wind_direction IN (<the ten names>) OR d.wind_speed IS NOT NULL`. The names are bound parameters built from the enums' `name`s.

- [x] **Step 1: Failing tests** (`insights_repository_map_rings_test.dart`, in-memory database, `MapTestSeed`):
  - Scope, once per read (`getMapSiteMonths`, `getMapBuddies`, `getMapCurrents`, `getMapWinds`): a planned dive, a dive excluded from statistics, a dive with no site, a dive at a site with latitude 95, another diver's dive and a dive the filter (`DiveFilterState(minDepth: 20)`) leaves out are all absent from `bySite`.
  - `a site's twelve counts add up to its dives`.
  - `a month matches getDivesBySeason for the same dives`: dives at `DateTime.utc(2025, 1, 31, 23, 30)` and `DateTime.utc(2025, 2, 1, 0, 30)` at one site; the site's months equal `getDivesBySeason()`'s counts (January 1, February 1).
  - `an Other Diver link is not a buddy`: the dive counts under `noBuddy`.
  - `a buddy linked twice on one dive counts once`.
  - `a buddy excluded from rankings is not named and counts as unnamed`: absent from `buddies` and `byBuddy`; `unnamed` 1; a dive with both an excluded and a named buddy is not unnamed.
  - `labels carry the suffix`: "Alex (Sydney)".
  - `text-only buddies are counted by the Solo vs Buddy rule`: texts "Kim", "None" and a text that only repeats the dive's Other Diver's name give `textOnlyDives` 1.
  - `a buddy dive with no site is counted off the map`.
  - `current readings are tallied per site`: two dives `northEast`/`moderate`, one `none`, one with neither, give heading northEast 2 (moderate 2), none 1, notRecorded 1.
  - `current on a dive with no site is tallied off the map`.
  - `wind sums speed for a mean`: north at 4 and 8 m/s, north with no speed, gives dives 3, speedSum 12, speedDives 2.
  - `the id loaders return exactly the dives a card counts`: for one site and for two, `getMapSitesDiveIds` length equals the tally's `dives`, `getMapCurrentDiveIds` its `recorded` (an unknown direction with no strength is left out), `getMapWindDiveIds` likewise, `getMapBuddyDiveIds` the `byBuddy` count.
- [x] **Step 2:** Run the test file. Expected: FAIL.
- [x] **Step 3:** Implement the seed helpers and the part file. Each member logs and rethrows as its neighbours do.
- [x] **Step 4:** Add the file to `_censusFiles`. Run the test file and `flutter test test/core/database/dive_stats_scope_census_test.dart`. Expected: PASS.
- [x] **Step 5: Scale test** (`insights_repository_map_rings_scale_test.dart`, modelled on `insights_repository_map_places_scale_test.dart`): 15,000 dives at 2,000 sites, 1,500 buddies, two buddy links on every dive, a current and a wind reading on every second dive, a buddy text on every tenth. Each of the four reads returns rows and takes under a second, with no filter and with `DiveFilterState(minDepth: 20)`. Run it (background, `timeout 900`). Expected: PASS; if a read is slow, fix the query plan, not the bound.
- [x] **Step 6:** Commit `feat(insights): reads for the map's rings and arrows`.

---

### Task 5: Providers and the diver guard

**Files:**
- Create: `lib/features/insights/presentation/providers/insights_map_ring_providers.dart`, `insights_map_arrow_providers.dart`
- Test: `test/features/insights/presentation/providers/insights_map_ring_providers_test.dart`, `insights_map_arrow_providers_test.dart`

**Interfaces (produces):**

```dart
/// [value] as the map may show it: only a result read for [current].
/// Otherwise the error if there is one, else loading.
AsyncValue<T> mapShownFor<T>(AsyncValue<T> value, String? Function(T data) diverOf, String? current);

final mapSeasonsProvider = FutureProvider<MapSeasons>(...);
final mapSeasonsShownProvider = Provider<AsyncValue<MapSeasons>>(...);
final mapBuddiesProvider = FutureProvider<MapBuddies>(...);
final mapBuddiesShownProvider = Provider<AsyncValue<MapBuddies>>(...);
/// The buddy the diver picked; null is all buddies. Session only. Watches
/// currentDiverIdProvider, so a diver switch resets it.
final mapBuddyChoiceProvider = StateProvider<String?>(...);
/// The choice while that buddy is in the shown data, else null.
final mapBuddyPickedProvider = Provider<String?>(...);
final mapCurrentsProvider / mapCurrentsShownProvider;    // MapArrows
final mapWindsProvider / mapWindsShownProvider;          // MapArrows
```

- [x] **Step 1: Failing tests** (a `ProviderContainer` with `insightsRepositoryProvider` overridden by a fake, as `insights_map_safety_providers_test.dart` does):
  - `a result read for the active diver is shown`.
  - `after a diver switch the held result is not shown`: the raw provider still holds diver A's value while B's read is pending; the shown provider is loading.
  - `a failed read after a switch shows the error, not the old data`.
  - `the picked buddy is cleared by a diver switch`.
  - `a picked buddy who is not in the data reads as all buddies, and returns when they do`.
  - The same first three for `mapCurrentsShownProvider` and `mapWindsShownProvider`.
  - `each provider re-reads when the filter changes`.
- [x] **Step 2:** Run both files. Expected: FAIL.
- [x] **Step 3:** Implement. `mapSeasonsProvider` stamps `MapSeasons(diverId: diverId, bySite: ...)`.
- [x] **Step 4:** Run both files. Expected: PASS.
- [x] **Step 5:** Commit `feat(insights): providers for the map's rings and arrows`.

---

### Task 6: The bubble's tap target

**Files:**
- Modify: `lib/features/insights/presentation/map/layers/site_bubble.dart`, `sites_layer.dart`
- Test: `test/features/insights/presentation/map/sites_layer_test.dart`

**Interfaces (produces):** `const int kSiteClusterRadius = 36;` in `site_bubble.dart`, replacing `_clusterRadius` in `sites_layer.dart`. A `SiteBubble` with an `onTap` takes taps inside the circle of radius `radius + kSiteBubblePadding` about its centre and nowhere else in its box. A merged bubble (no `onTap`) is unchanged.

- [x] **Step 1: Failing tests** (in `sites_layer_test.dart`): `a tap in the corner of a bubble's box does not open the site` (tap at the box's top-left plus (1, 1): no selection); `a tap on the bubble's edge opens the site` (tap at centre plus (radius + 2, 0)); the existing centre-tap tests stay green.
- [x] **Step 2:** Run the file. Expected: the corner test FAILS.
- [x] **Step 3:** Implement with a `SingleChildRenderObjectWidget` whose `RenderProxyBox.hitTest` refuses a position outside the circle, in place of `HitTestBehavior.opaque` on the single bubble.
- [x] **Step 4:** Run the file. Expected: PASS.
- [x] **Step 5:** Commit `feat(insights): a site bubble takes taps on its circle, not its box`.

---

### Task 7: Bands and painters

**Files:**
- Create: `lib/features/insights/presentation/map/layers/site_anchored_geometry.dart`, `site_ring_painters.dart`, `site_arrow_painters.dart`
- Test: `test/features/insights/presentation/map/site_anchored_geometry_test.dart`, `site_mark_painters_test.dart`

**Interfaces (produces):**

```dart
// site_anchored_geometry.dart
const String kSeasonsLayerId = 'seasons', kBuddiesLayerId = 'buddies',
    kCurrentLayerId = 'current', kWindLayerId = 'wind';
/// Inside to outside, which is also lowest draw order first.
const List<String> kSiteAnchoredLayerIds = [kSeasonsLayerId, kBuddiesLayerId, kCurrentLayerId, kWindLayerId];
const double kSiteRingThickness = 7, kSiteRingGap = 2, kSiteArrowLength = 16,
    kSiteArrowLane = 4, kSiteMarkPadding = 4, kSiteCentreDotRadius = 3;

@immutable class SiteBands {
  final double bubble;
  final ({double inner, double outer})? seasons, buddies;
  final double arrowStart;          // where an arrow's tail sits
  final double outer;               // the outermost ink
  double get extent => 2 * (outer + kSiteMarkPadding);
}
/// Bands for a bubble of [bubbleRadius] with the layers in [on]. A ring's
/// inner edge is the band inside it plus the gap; arrows start a gap outside
/// the outermost ring (or the bubble) and add kSiteArrowLength when Current
/// or Wind is on.
SiteBands siteBands({required double bubbleRadius, required Set<String> on});

/// One layer's ink in a site's mark.
abstract class SiteMarkPart {
  String get layerId;
  /// [rotation] is the map's, in radians. [outline] is the theme's primary
  /// colour when this part's card is open, else null (the white outline).
  void paint(Canvas canvas, Offset centre, double rotation, Color? outline);
  bool hits(Offset fromCentre, double rotation);
}
/// What a layer gives the shared mark: its part for [siteIds] (one site, or
/// a merged mark's), or null while it loads or has nothing to draw there.
abstract class SiteAnchoredSource {
  const SiteAnchoredSource();
  String get layerId;
  Color get hue;                                        // the centre dot's colour
  SiteMarkPart? watchPart(WidgetRef ref, List<String> siteIds, SiteBands bands);
}

// site_ring_painters.dart
class MonthRingPart implements SiteMarkPart { MonthRingPart({required List<int> months, required ({double inner, double outer}) band}); }
class BuddyRingPart implements SiteMarkPart {
  BuddyRingPart.split({required List<MapBuddyArc> arcs, required band});
  BuddyRingPart.share({required double share, required Color color, required band});
}
class CentreDotPart implements SiteMarkPart { CentreDotPart({required this.layerId, required Color color}); }

// site_arrow_painters.dart
enum SiteArrowStyle { current, wind }     // wind: hollow head, thinner shaft
class ArrowsPart implements SiteMarkPart {
  ArrowsPart({required this.layerId, required SiteArrowStyle style,
      required List<({double bearing, int step})> arrows, required double start});
}
class RoundMarkPart implements SiteMarkPart { RoundMarkPart({required this.layerId, required Color color, required double start}); }
```

Painting rules: a month segment with no dives is the white outline alone; one with dives fills with `MapDataColors.seasonsTones[step - 1]`. The month ring and the round mark paint at minus `rotation` (January, and the round mark, stay at the top of the screen). An arrow paints at its bearing in the marker's own space, its tail at `start`, offset `kSiteArrowLane` to the left of its ray for `current` and to the right for `wind`. Shaft widths for steps 0, 1, 2: 2, 3.5, 5 for current and 1.5, 2.5, 3.5 for wind. The round mark is a hollow circle of radius 4 centred `start + kSiteArrowLength / 2` from the centre, in its layer's hue. The pale "no buddy" arc and the share track are `MapDataColors.outline` at 70% with a 1 px `MapDataColors.buddies` edge. `hits` for a ring is the annulus of its band (a share ring's whole track counts); for an arrow, within 6 px of its shaft or head; for the round mark and the centre dot, within 8 px of their centre.

- [x] **Step 1: Failing tests.** `site_anchored_geometry_test.dart`:
  - `bands close up`: bubble 6, all four on gives seasons 8 to 15, buddies 17 to 24, `arrowStart` 26, `outer` 42, `extent` 92; with Seasons off, buddies 8 to 15, `arrowStart` 17; with only Current on, `arrowStart` 8, `outer` 24; with only Seasons on, `outer` 15.
  - `a large bubble`: bubble 28, all on gives `outer` 64, `extent` 136.

  `site_mark_painters_test.dart`:
  - `a month ring is hit on its band and not inside or outside it`, at rotation 0 and at 1.0.
  - `an arrow is hit along its shaft and not beside it`: bearing 90, start 26: (34, -4) hits for current (left lane), (34, 20) does not.
  - `current and wind on one bearing do not overlap`: the two parts' hit areas at bearing 0 share no point on their shafts' centre lines.
  - `the round mark stays at the top of the screen on a rotated map`: told a rotation of pi / 2 it is hit at (-(start + 8), 0) and not at (0, -(start + 8)); at rotation 0 the reverse.
  - `painting never throws`: every part paints on a `PictureRecorder` canvas with empty months, one arc, zero arrows and two arrows.
- [x] **Step 2:** Run both files. Expected: FAIL.
- [x] **Step 3:** Implement the three files.
- [x] **Step 4:** Run both files. Expected: PASS.
- [x] **Step 5:** Commit `feat(insights): bands and painters for marks around a site`.

---

### Task 8: The shared layer and Seasons

**Files:**
- Create: `lib/features/insights/presentation/map/layers/site_anchored_layer.dart`, `ring_marks.dart` (`SeasonsSource`; `BuddiesSource` joins it in Task 9), `seasons_layer.dart`
- Test: `test/features/insights/presentation/map/site_anchored_layer_test.dart`, `seasons_layer_test.dart`

**Interfaces (consumes Tasks 2, 5, 6, 7; produces):**

```dart
// site_anchored_layer.dart
/// The sources of the four layers. Seasons alone for now.
const List<SiteAnchoredSource> kSiteAnchoredSources = [SeasonsSource()];
/// What each of the four layers' buildMapLayer returns. It draws only when
/// [layerId] is the first of kSiteAnchoredLayerIds that is on.
class SiteAnchoredLayer extends ConsumerStatefulWidget { const SiteAnchoredLayer({super.key, required this.layerId}); }
/// One site's, or a merged mark's, bands. Public for tests.
class SiteAnchoredMark extends ConsumerWidget { ... final List<String> siteIds; final SiteBands bands; }

// seasons_layer.dart
class SeasonsLayer extends InsightsMapLayer { const SeasonsLayer(); }   // id seasons, drawOrder 25
```

Behaviour of `SiteAnchoredLayer`:

- Sites: `siteMapSitesProvider` and `siteMapPaintProvider` while `kSitesLayerId` is on (radius `paint.radiusOf`, merged `paint.radiusOfMerged` of `SiteMapValues.combine`), else `siteMapAggregatesProvider` with `kSiteBubbleMinRadius` for both. One `Marker` per site, keyed by site id, in the list's order, sized `siteBands(...).extent`, whether or not there is anything to draw there.
- Options: `maxClusterRadius: kSiteClusterRadius`, `computeSize` from the merged bands, `markerChildBehavior: true`, `showPolygon: false`, `zoomToBoundsOnClick: false`, `spiderfyCluster: false` always, `onClusterTap` calling `InsightsMapFrame.maybeOf(context)?.zoomToBounds(node.bounds)`, through `WorldWrappedMarkerClusterLayer`.
- The marker list is rebuilt only when the site list, the paint, the set of the four layers that are on, whether Sites is on, or the language changes (as `_SitesMapLayerState` caches it). Data, selection and the picked buddy reach a mark through what it watches.
- The map's rotation is held in a `ValueNotifier<double>` updated in `build` from `MapCamera.of(context).rotationRad` and handed to each mark's painter as `repaint`, so a rotation repaints and rebuilds nothing.
- `SiteAnchoredMark` asks each source that is on for its part, adds a `CentreDotPart` in the innermost on layer's hue when Sites is off, and paints them in one `CustomPaint` whose painter's `hitTest` is true only on a part's ink. A tap on ink selects the part hit, outermost first: one site through `toggleMapSelection(ref, part.layerId, siteId)`. Off its ink a single mark takes no tap.
- A merged mark's tap zooms (the plugin's target). From `kInsightsClusterMaxZoom` in, the merged mark is wrapped in an opaque `GestureDetector` over its box: on ink `toggleMapGroupSelection(ref, part.layerId, siteIds)`, off ink `selectedMapItemProvider` is set to null.
- The part of the layer whose card is open for this mark (`isMapItemSelected`, `isMapGroupSelected`) is painted with the theme's primary colour as its outline.
- Semantics: one node per mark, a button, labelled `insights_map_semantics_mark(<titles of the layers with a part here, joined by ", ">, <site name, or insights_map_cluster_sites(n)>)`; its tap opens the innermost part's card.

Seasons:

- `SeasonsSource.watchPart`: `addMonths` of the members' months from `mapSeasonsShownProvider`; null when none has a dive.
- Legend (`MapLegendBlock.async` on the shown provider, empty when `bySite` is empty): a small ring swatch with `insights_map_seasons_legendRing`, and a four-tone strip with `insights_map_seasons_legendStrength`.
- Options: `mapOptionNotes` with `insights_map_legend_none` when the shown data is loaded and empty; nothing otherwise.
- Card (`MapRecordCard`, title the site's name from `siteMapAggregatesProvider`; for a group `insights_map_cluster_sites(n)`): facts `insights_map_seasons_cardSummary(insights_map_card_dives(total), monthsWithDives)` and `insights_map_seasons_cardBusiest(month name, insights_map_card_dives(n))`; body twelve rows `insights_map_legend_labelCount(month name, n)`, zero months included, each with a bar whose length is the month over the busiest; actions Open site (one site only, `context.push('/sites/<id>')`) and View dives (`openChartDives` with `getMapSitesDiveIds`). A site gone from loaded data returns `ClearMapSelection`.
- `watchFramePoints`: the positions of the sites in `siteMapAggregatesProvider` that are keys of the shown `bySite`.

Tests override `enabledInsightsMapLayersProvider` with the layers under test, since the shared widget reads it.

- [x] **Step 1: Failing tests.** `site_anchored_layer_test.dart` (Seasons as the layer under test, fixtures overriding `siteMapAggregatesProvider`, `siteMapSitesProvider`'s inputs and `mapSeasonsProvider`):
  - `there is one mark per site the Sites layer draws, in its order`.
  - `a merged ring is centred on its merged bubble`: three sites 300 m apart with Sites and Seasons on; at zooms 6, 9 and 12 the centres of the `SiteBubble`s and of the `SiteAnchoredMark`s are the same set of points.
  - `with Sites off the ring draws round a centre dot at the smallest radius`.
  - `a tap on the ring opens the Seasons card and a tap on the bubble opens the site`.
  - `a tap in the empty corner of a ring's box reaches the map`: a card is open; tapping the corner closes it (the harness's map gets an `onTap` that clears the selection, as the page's does) and selects nothing.
  - `a tap on a merged ring zooms to its sites` (an `InsightsMapFrame` records the bounds).
  - `at the closest zoom a tap on a merged ring opens one card for its sites`: two sites at one position, zoom `kInsightsClusterMaxZoom`; the selection is a group of both ids; a tap off its ink clears it.
  - `a mark of a layer placed around the site keeps its tap`: with `PlannedLayer` drawn above, tapping the planned mark opens the planned card.
  - `the month ring stays upright on a rotated map`: after `controller.rotate(90)` the painter's rotation notifier is pi / 2 and the marker list was not rebuilt (same `Marker` instances).
  - `only the lowest of the four that is on draws the cluster layer`: with two of the four enabled, one `WorldWrappedMarkerClusterLayer` is built by them.
  - `2,000 sites build and merge`: 2,000 sites pump and settle at zoom 3 without error.

  `seasons_layer_test.dart`: `the legend shows the ring and the strength strip`; `with nothing to draw the legend and the switch both say None in this view`; `the card gives the summary, the busiest month and twelve months`; `a group card adds the sites' months`; `the card of a site that left the data closes`; `the legend offers Retry when the read fails`; `frame points are the sites with months`; `one site with one dive draws one full-strength segment`; `a long site name is cut to one line at 360 px and 2x text`; `in Arabic the ring still reads clockwise from the top` (the painter takes no text direction).
- [x] **Step 2:** Run both files. Expected: FAIL.
- [x] **Step 3:** Implement the three files.
- [x] **Step 4:** Run both files and `test/features/insights/presentation/map/sites_layer_test.dart`. Expected: PASS.
- [x] **Step 5:** Commit `feat(insights): Seasons layer and the shared mark around a site`.

---

### Task 9: Buddies

**Files:**
- Create: `lib/features/insights/presentation/map/layers/buddies_layer.dart` (and `buddies_card.dart` if the layer passes 400 lines)
- Modify: `ring_marks.dart` (`BuddiesSource`), `site_anchored_layer.dart` (append to `kSiteAnchoredSources`)
- Test: `test/features/insights/presentation/map/buddies_layer_test.dart`

**Interfaces (produces):** `class BuddiesLayer extends InsightsMapLayer` (id `buddies`, drawOrder 26); `class BuddiesSource extends SiteAnchoredSource`.

- `BuddiesSource.watchPart`: `MapBuddySite.combine` of the members from `mapBuddiesShownProvider`. All buddies: `BuddyRingPart.split(buddyArcs(site, data.colouredIds))`, colours `MapDataColors.categorical[colourIndex]`, Others `MapDataColors.other`. One buddy (`mapBuddyPickedProvider`): `BuddyRingPart.share` with `buddyShare`, in the buddy's categorical colour when coloured, else `MapDataColors.buddies`; null where the share is null.
- Options: a "Buddy" row built like `_SightingsOptions` (`sitesOptionField` and a `DropdownMenu<String>` with `enableFilter: true`, key `insights_map_buddies_buddy`): "All buddies", then every `data.buddies` entry with its dives as the trailing text. With no buddy in the view the row is disabled and `insights_map_buddies_noneToPick` is shown under it. Under it, `mapOptionNotes` with the legend's notes whenever the layer draws nothing.
- Legend. All buddies: a swatch row per coloured buddy present on the map, then Others and "No linked buddy" when any site has them. One buddy: one swatch with the buddy's label and `insights_map_buddies_legendShare`. Notes: `legendTextOnly(n)` and `legendOffMap(n)` when above zero. Empty (nothing drawn and no note) says `insights_map_legend_none`.
- Card. All buddies: fact `insights_map_card_dives(site.dives)`; body a row per named buddy at the site, most dives first, `insights_map_card_labelValue(label, insights_map_card_dives(n))`, then `labelValue(insights_map_buddies_others, ...)` for `unnamed` above zero, then `insights_map_buddies_cardNoLinked(noBuddy)`; View dives through `getMapSitesDiveIds`. One buddy: fact `insights_map_buddies_cardShare(n, site.dives, label)`; View dives through `getMapBuddyDiveIds`. Open site for one site. A one-buddy card for a site with no dive with that buddy, or a site gone from the data, returns `ClearMapSelection`.
- `watchFramePoints`: all buddies, every site in `bySite`; one buddy, the sites with that buddy.

- [x] **Step 1: Failing tests** (`buddies_layer_test.dart`): `the ring is split by buddy in legend order`; `an eighth buddy draws as Others`; `a site with no buddy dives draws one pale ring`; `picking a buddy turns the ring into their share and hides sites without them`; `the picker lists buddies most dives first and filters as you type`; `with no buddy in the view the picker is disabled and says why`; `the legend lists the coloured buddies present, then Others and No linked buddy`; `the legend notes text-only buddies and buddy dives off the map, and the switch repeats them when nothing is drawn`; `the all-buddies card lists buddies, others and dives with no buddy`; `the one-buddy card gives the share and opens that buddy's dives` (an injected opener records the loader's arguments); `a group card adds the sites' counts`; `a picked buddy the filter removes falls back to all buddies and closes the card`; `a buddy excluded from rankings is in neither the picker nor the card`; `a 60-character buddy label is cut in the legend and the card at 360 px`; `all four bands close up and open as layers switch` (the buddy ring's band moves inward when Seasons goes off).
- [x] **Step 2:** Run the file. Expected: FAIL.
- [x] **Step 3:** Implement.
- [x] **Step 4:** Run the file and `site_anchored_layer_test.dart`. Expected: PASS.
- [x] **Step 5:** Commit `feat(insights): Buddies layer on the map`.

---

### Task 10: Current and Wind

**Files:**
- Create: `lib/features/insights/presentation/map/layers/arrow_marks.dart` (`CurrentSource`, `WindSource`), `arrow_layer_parts.dart` (the legend, options and card both layers share, driven by an `ArrowLayerKind`), `current_layer.dart`, `wind_layer.dart`
- Modify: `site_anchored_layer.dart` (append both sources)
- Test: `test/features/insights/presentation/map/current_layer_test.dart`, `wind_layer_test.dart`

**Interfaces (produces):** `class CurrentLayer` (id `current`, drawOrder 27), `class WindLayer` (id `wind`, drawOrder 29), both `InsightsMapLayer`.

- Sources: `MapArrowTally.combine` of the members. With headings: `ArrowsPart` of `arrowHeadings`, each at `compassBearing(point)` for Current and `downwindBearing(compassBearing(point))` for Wind, step `strengthStep(typicalStrength(h))` or `windStep(meanSpeed(h))`. With `hasRoundMark`: `RoundMarkPart`. Else null.
- Legend (always while on). Current: an arrow swatch with `insights_map_current_legendPoints`; three arrow swatches of rising thickness with the light, moderate and strong names; the round mark with `insights_map_arrows_legendNoSingle`; the note `insights_map_arrows_legendUpToTwo`; notes `legendNotRecorded(data.notRecorded)` and `legendOffMap(data.offMap.recorded)` when above zero. Wind: the same with `insights_map_wind_legendPoints` and the steps `stepBelow(formatWindSpeed(5.5))`, `stepBetween(formatWindSpeed(5.5), formatWindSpeed(10.8))`, `stepFrom(formatWindSpeed(10.8))`. With no dive in the view at all (`bySite` empty and both notes zero) the block says `insights_map_legend_none` under the direction sentence.
- Options: `mapOptionNotes` with the direction sentence always, and the legend's notes (or None in this view) when no site draws a mark.
- Card. Fact `cardRecorded(tally.recorded, tally.dives)`. Body: a row per heading, most dives first (ties clockwise), `labelValue(direction name, ...)` where Current's value is `cardMostlyLight|Moderate|Strong(dives)` or `cardStrengthUnknown(dives)`, and Wind's is `cardAverage(dives, formatWindSpeed(mean))` or `cardSpeedUnknown(dives)`; then `labelValue` rows for none (Current: the direction enum's None; Wind: `insights_map_wind_calm`), variable, and `insights_map_current_strengthOnly` or `insights_map_wind_speedOnly`, each when above zero. Wind headings are named by the stored direction. Actions: View dives (`getMapCurrentDiveIds` or `getMapWindDiveIds`), Open site for one site.
- `watchFramePoints`: the sites whose tally `drawsMark`.

- [x] **Step 1: Failing tests.** `current_layer_test.dart`: `a site draws an arrow at its most common heading` (the part's first bearing is 45 for northEast); `a second heading with a quarter of the dives draws a second arrow`; `thickness steps with the typical strength`; `a site with readings and no heading draws the round mark`; `a site with nothing recorded draws nothing`; `a merged mark adds its sites' headings`; `the legend says which way an arrow points, and the switch repeats it`; `the legend notes dives with no current recorded and current off the map`; `with no site to draw the switch says why`; `the card lists headings with their typical strength, then None, Variable and Strength only`; `a heading with no strength says so on the card`; `View dives opens the dives with a reading`; `the legend offers Retry when the read fails`.

  `wind_layer_test.dart`: `a north wind draws an arrow pointing south` (bearing 180); `the card names the wind by where it comes from`; `thickness steps with the mean speed`; `the legend gives the bounds in the diver's unit` (km/h under metric settings, knots under imperial); `a heading with no speed says so on the card`; `Calm, Variable and Speed only rows appear when present`; `with Current also on the two arrows at one bearing sit in separate lanes` (both parts present, their hit areas disjoint along the shafts).
- [x] **Step 2:** Run both files. Expected: FAIL.
- [x] **Step 3:** Implement.
- [x] **Step 4:** Run both files and `site_anchored_layer_test.dart`. Expected: PASS.
- [x] **Step 5:** Commit `feat(insights): Current and Wind layers on the map`.

---

### Task 11: Catalogue and the page

**Files:**
- Modify: `lib/features/insights/presentation/map/insights_map_catalogue.dart` (`SeasonsLayer()`, `BuddiesLayer()`, `CurrentLayer()`, `WindLayer()` after `JourneyLayer()`)
- Modify: `test/features/insights/presentation/map/insights_map_catalogue_test.dart`, `test/features/insights/presentation/pages/insights_map_page_fixtures.dart`, `insights_map_page_layers_test.dart`

- [x] **Step 1: Failing tests.** Catalogue test: "Your dives" reads Sites, Dive density, Journey lines, Seasons, Buddies, Current, Wind, Entry and exit points, Records and extremes, Planned dives, Near-misses, Safety findings; the group indexes are twelve 0s, four 1s, three 2s, five 3s; the draw order list gains `seasons`, `buddies`, `current` after `gpsTracks` and `wind` between `undived` and `sites`. Page test: 24 rows; the section headings sit between rows 11 and 12, 15 and 16, 18 and 19; Near-misses is row 10. Fixtures: `mapPageOverrides` gains overrides of `mapSeasonsProvider`, `mapBuddiesProvider`, `mapCurrentsProvider` and `mapWindsProvider` with one site's data each (stamped with the base overrides' diver id). New page tests: `with all four on, one mark carries every band at the site and each band opens its own layer's card`; `switching the diver shows none of the previous diver's rings, legends or cards` (the four raw providers keep the old value; the page shows none of it); `a ring's card closes when its layer is switched off`.
- [x] **Step 2:** Run both files. Expected: FAIL.
- [x] **Step 3:** Register the four layers and extend the fixtures.
- [x] **Step 4:** Run both files and `test/features/insights/presentation/pages/insights_map_page_test.dart`. Expected: PASS.
- [x] **Step 5:** Commit `feat(insights): register the Seasons, Buddies, Current and Wind layers`.

---

### Task 12: The dive editor hint

**Files:**
- Modify: `lib/shared/widgets/forms/form_row.dart` (`FormRow.picker` gains `helpText`, drawn as the toggle row draws its own), `lib/shared/widgets/forms/enum_picker_row.dart` (`helpText`, passed through), `lib/features/dive_log/presentation/widgets/dive_detail/editing/dive_environment_card_editor.dart`
- Modify only if its Current Direction field is an `EnumPickerRow` or has a helper slot of its own: `lib/features/dive_log/presentation/pages/bulk_dive_edit_page_form.dart`
- Test: `test/features/dive_log/presentation/widgets/dive_detail/editing/dive_environment_card_test.dart`, and the `EnumPickerRow` test file under `test/shared/widgets/forms/`

- [x] **Step 1: Failing tests:** `the Current Direction row says which way a direction means` (the card shows "The way the water flows" under the row, set or not set); `a picker row shows its help text under the row and the whole row still opens the sheet`.
- [x] **Step 2:** Run both files. Expected: FAIL.
- [x] **Step 3:** Implement.
- [x] **Step 4:** Run both files. Expected: PASS.
- [x] **Step 5:** Commit `feat(dive-log): say which way a current direction points`.

---

### Task 13: Finish

- [x] **Step 1: The five review problems**, checked against each of the four layers, fixing what fails with a test first:
  1. The read agrees with the screen it mirrors: months with the Seasonal chart, buddy counts with Top buddies, text-only with the Solo vs Buddy card, wind direction with the dive page.
  2. No data of a previous diver after a switch, including a failed reload and a failed diver lookup.
  3. Every record the map cannot place is counted in the legend.
  4. No mark covers another mark's or a bubble's tap target.
  5. A layer that draws nothing says why under its switch.
- [x] **Step 2:** `dart format .`, `flutter analyze` (whole repo). Expected: no issues. Run every test file this plan created or changed, by path.
- [x] **Step 3: After screenshots.** Extend the shots test with fixtures of 40 sites: each layer alone, all four with Sites on and with Sites off, one-buddy mode, each layer's card, the layers panel with the four switches and their notes, and the dive editor hint; desktop and phone, light and dark. Run with `--dart-define=STAGE=after`, copy the PNGs to the scratchpad, then delete `test/_pr_shots/`.
- [x] **Step 4:** Add an "As built" section to this plan listing what changed from the text, and a "Settled while building" list to the spec if any decision was made. Commit `docs(insights): record the rings and arrows plan as built`.
