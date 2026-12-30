# Insights map step 4 (places around the diving) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans (inline, chosen by the build-feature workflow) to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add seven layers to the Insights map (Incidents, Safety findings, Dive centres, Emergency chambers, Wish list, Sites not dived, Landmarks), all off by default (issue #6306, part of #5870).

**Architecture:** Each layer is one `InsightsMapLayer` in `kInsightsMapLayers` with its own light read, provider, marks, legend block and card, exactly as step 3's layers are. Reads that touch the database are new part files of `InsightsRepository`; chambers are composed in a provider from the emergency card's own sources. Pure rules (fill mix, ring radii, which chambers are drawn, severity merging) live in `domain/map/` and are tested without a database.

**Tech Stack:** Flutter, Riverpod 3 (legacy `StateProvider`), Drift `customSelect`, flutter_map 8, flutter_map_marker_cluster, latlong2.

**Spec:** `docs/design/specs/2026-12-29-insights-map-places-design.md` (steps 1 to 3: `2026-12-18-insights-map-design.md`, `2026-12-18-insights-map-measures-design.md`, `2026-12-23-insights-map-records-design.md`).

## As built

This plan is the record of how the work was laid out, not a description of
the code. Where the two differ the code and the spec are right; the spec's
"Settled while building" list gives the reasons. What changed from the
text below:

- **Wording.** The layer is "Near-misses", not "Incidents", and its strings
  say near-miss. English strings use the app's spelling ("Dive centers").
  The code id of the layer is still `incidents`.
- **Draw order.** Chambers draw at 39, above the site bubbles, not at 26.
- **Strings.** 58 keys. `findings_otherRule` and `card_wishPlanned` were
  not added: `insights_map_legend_other` and `diveLog_planned_chip` are
  reused.
- **Tasks 8 to 11.** The reads of the Wish list, Sites not dived and
  Landmarks layers were written with Task 8's, since they share the
  standing-wish clause. Tasks 9 to 11 were the layers alone.
- **Sites not dived.** Ten thousand sites build and merge with no thinning
  by view; Task 10's fallback was not needed.
- **Tests.** The page test's fixtures moved to
  `insights_map_page_fixtures.dart` to keep the test file under 800 lines.
- **Colours.** `findingsInfo` is `0xFF7D6B83` (4.9:1), so the count written
  on it in white stays readable.

## Global Constraints

- **In scope** means `_diveFilter(filter, alias: 'd')` plus `AND d.diver_id = ?` when a diver is given, as `getSiteMapAggregates` builds it. **A view filter is on** when `_viewFilterOnly(filter, alias: 'd').clause.isNotEmpty`.
- **Drawable position:** both coordinates non-null and in range. Sites use `_siteOnMapSql`; dive centres, chambers and landmarks use the same bounds on their own columns. Out of range counts as no position.
- **Parameters follow the SQL text.** `VisibilityFilter.sqlFragment` and `topLevelTripFilter` bind positional `?`; never mix with `?1`.
- **Site visibility** (`VisibilityFilter.sqlFragment(kind: SharedItemKind.site)`) applies to reads of the library (Wish list, Sites not dived, Landmarks with no view filter, the chamber layer's sites). Reads that reach a site through the diver's dives (Incidents, Safety findings, Landmarks under a view filter) carry no visibility clause.
- **Owner rules, copied from each record's own page:** incidents and diver-added chambers `diver_id = ? OR diver_id IS NULL`; dive centres `diver_id = ?`.
- **Census:** every member of the two new repository part files whose SQL names `FROM dives` or `JOIN dives` contains `_diveFilter(`, `DiveStatsScope` or a `stats-scope-exempt: <reason>` comment. Both files are added to `_censusFiles` in `test/core/database/dive_stats_scope_census_test.dart`.
- Providers follow `insights_map_record_providers.dart`: watch `insightsRepositoryProvider`, `currentDiverIdProvider` and (only when the layer follows the filter) `insightsFilterProvider`; `ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter))`; `retainFor(ref, const Duration(minutes: 5))`; `await awaitInsightsFilterCaches(ref)` when filtered. `watchInsightsChanges` does not follow the tables these layers add, so each provider also ticks on the stream its task names.
- A layer that is off watches nothing: every `ref.watch` lives in a widget the layer builds or in `watchFramePoints`.
- All seven layers: `onByDefault => false`. Draw orders: chambers 26, undived 28, diveCentres 33, wishList 35, landmarks 37, findings 42, incidents 44.
- Units through `unitFormatterProvider` (`formatGeoDistance`, `formatDepth`, `formatDate`, `formatDateRange`). Colours from `MapDataColors`, spacing from `Spacing`, radii from `Radii`, type from the theme; no literals (`docs/developer/ui-conventions.md`).
- Strings in all 12 ARB files (ar, de, en, es, fr, he, hu, it, ja, nl, pt, zh), inserted after the last `insights_map_` key in each, then `flutter gen-l10n`. Arabic plurals carry zero, one, two, few, many, other. French and Portuguese singular branches use `{count}`. A value of two or more words equal to English needs an entry in `test/l10n/kept_english_values.dart`.
- The incident narrative, contributing factors and lessons are never selected by any query in this plan.
- No em-dashes anywhere. No file over 800 lines; a layer past about 400 splits its card or legend into a file beside it. Paths via `p.join` in tests. Tests restore global state (`EmergencyDataService.resetCacheForTesting()` in `addTearDown` wherever bundled chambers are set).
- Run only the test files a task names, by path, each background run wrapped in `timeout 900`. Never `--build-filter`.
- Commit after each task: `feat(insights): <task summary>`. No attribution lines. Stage explicit paths.

## Review Focus

1. A site at longitude 179.9 and a chamber at longitude -179.9 (22 km apart): the chamber is "within range", and its rings are split at the date line into separate lines with every point inside -180..180, never one line across the world. (Task 3 tests `nearness is measured across the date line` and `a ring that crosses the date line is split there`.)
2. Out-of-range or half-missing coordinates on a dive centre, a diver-added chamber or a landmark (latitude 95, or a latitude with no longitude): counted as "no position", never drawn, never thrown on. (Task 7 test `a centre with a bad position is counted, not drawn`; Task 3 test `a chamber without a usable position is counted`; Task 11 test `a feature with a bad position is left out`.)
3. A finding whose `rule_id` this build does not know, and one whose `severity` text it does not know (read as info): both are counted as the dive list badge counts them, the first is listed under "Other", and neither throws. (Task 3 test `unknown rules merge into Other`; Task 4 test `a finding of an unknown rule is counted`.)
4. A card open on a mark that an option removes (a Safety findings card on a site with only info-level findings, then "Include info-level" switched off): the card closes and the legend returns. (Task 6 test `switching info-level off closes a card it emptied`.)
5. No sites at all, with one diver-added chamber that has no position: the chamber layer draws nothing, counts the chamber, says there are no sites to measure from, and does not fail on an empty site list. (Task 3 test `no sites and no usable chamber`; Task 8 test `with nothing to measure from the legend says so`.)

---

### Task 0: Before screenshots

**Files:** Create (never committed, deleted in Task 13): `test/_pr_shots/insights_map_places_shots_test.dart`

- [ ] **Step 1:** Write a throwaway golden test that pumps `InsightsMapPage(embedded: true)` with the overrides `insights_map_page_layers_test.dart` builds (tiles from `serveFakeHost('tile.openstreetmap.org')`), opens the layers panel, loads Roboto and MaterialIcons from the SDK's `bin/cache/artifacts/material_fonts` with `FontLoader`, and writes goldens at 1400x900 and 390x844 (devicePixelRatio 2), light and dark, named by `--dart-define=STAGE=before|after`. This is a headless widget golden under plain `flutter test`: no `-d macos`, no app window.
- [ ] **Step 2:** Run with `--update-goldens --dart-define=STAGE=before`. Copy the four PNGs to the scratchpad as `01-map-panel-before.png`, `01-map-panel-before-dark.png`, `01-map-panel-before-phone.png`, `01-map-panel-before-phone-dark.png`.

---

### Task 1: Strings, colours and the Places section

**Files:**
- Modify: `lib/l10n/arb/app_*.arb` (12), generated `lib/l10n/arb/app_localizations*.dart`
- Modify: `lib/core/theme/map_data_colors.dart`, `test/core/theme/map_data_colors_test.dart`
- Modify: `lib/features/insights/presentation/map/insights_map_layer.dart`, `insights_map_panel.dart`
- Modify (if a kept-English value is needed): `test/l10n/kept_english_values.dart`

**Interfaces (produces):**

`enum InsightsMapLayerGroup { yourDives, routesAndTrips, lifeAndPhotos, places }`; the panel's switch gains `places => l10n.insights_map_group_places`.

`MapDataColors` gains, each also in `layerHues` under the same name:

| Name | Value | Contrast on white |
| --- | --- | --- |
| `diveCentres` | `0xFF00838F` | 4.5 |
| `chambers` | `0xFF283593` | 10.4 |
| `wishList` | `0xFF8D6E00` | 4.8 |
| `undived` | `0xFF5F6368` | 6.1 |
| `incidentsMinor` | `0xFFEF5350` | 3.5 |
| `incidentsModerate` | `0xFFC62828` | 5.6 |
| `incidentsSerious` | `0xFF7F0000` | 11.0 |
| `findingsInfo` | `0xFF8E7C93` | 3.9 |
| `findingsCaution` | `0xFF6B5B73` | 6.2 |
| `findingsSignificant` | `0xFF453750` | 11.0 |

English strings (key suffix after `insights_map_`; "plural" means one and other forms on `count: int`):

| Key | English |
| --- | --- |
| `group_places` | Places |
| `layer_incidents` | Incidents |
| `layer_findings` | Safety findings |
| `layer_diveCentres` | Dive centres |
| `layer_chambers` | Emergency chambers |
| `layer_wishList` | Wish list |
| `layer_undived` | Sites not dived |
| `layer_landmarks` | Landmarks |
| `legend_notFiltered` | Not affected by the filter |
| `legend_labelCount` (label: String, count: int) | {label}: {count} |
| `card_reports` (plural) | {count} report / {count} reports |
| `legend_reportsUnplaced` (plural) | {count} report can't be placed on the map / {count} reports can't be placed on the map |
| `option_includeInfo` | Include info-level |
| `legend_findingsOff` | Safety review is switched off |
| `legend_unreviewed` (plural) | {count} dive in this view hasn't been reviewed / {count} dives in this view haven't been reviewed |
| `legend_findingsNoSite` (plural) | Findings on {count} dive with no site aren't on the map / Findings on {count} dives with no site aren't on the map |
| `card_findings` (plural) | {count} finding / {count} findings |
| `card_findingsOnDives` (findings: String, plural) | {findings} on {count} dive / {findings} on {count} dives |
| `findings_otherRule` | Other |
| `centreSize_dives` | Dives |
| `centreSize_fills` | Gas fills |
| `centreSize_same` | Same size |
| `legend_centres` (plural) | {count} dive centre / {count} dive centres |
| `legend_centreSizeDives` | Larger marks have more dives |
| `legend_centreSizeFills` | Larger marks have more gas fills |
| `legend_centresNoPosition` (plural) | {count} dive centre has no position / {count} dive centres have no position |
| `legend_fillsNoCentre` (plural) | {count} gas fill names no dive centre / {count} gas fills name no dive centre |
| `legend_passportFills` | Fills in a cylinder's own history have no place and aren't counted |
| `card_divesYears` (dives, years: String) | {dives}, {years} |
| `card_yearRange` (from, to: String) | {from} to {to} |
| `card_fills` (plural) | {count} gas fill / {count} gas fills |
| `card_fillsByMix` (fills, mixes: String) | {fills}: {mixes} |
| `fillMix_air`, `_nitrox`, `_oxygen`, `_trimix`, `_heliox` (count: int) | {count} air, {count} nitrox, {count} oxygen, {count} trimix, {count} heliox |
| `fillMix_unknown` (count: int) | {count} mix not recorded |
| `card_openCentre` | Open centre |
| `option_rings` | Distance rings |
| `legend_chambers` (plural) | {count} chamber / {count} chambers |
| `legend_rings` (near, mid, far: String) | Rings at {near}, {mid} and {far} |
| `legend_chamberUnconfirmed` | Not confirmed for diving emergencies |
| `legend_straightLine` | Straight-line distance, not travel time. |
| `legend_chambersIncomplete` | This list is not complete. A place with no ring may still have a chamber. |
| `legend_chambersNoPosition` (plural) | {count} chamber has no position / {count} chambers have no position |
| `legend_sitesBeyond` (distance: String, plural) | {count} of your sites is more than {distance} from a chamber listed here / {count} of your sites are more than {distance} from a chamber listed here |
| `legend_chambersNoSites` | No sites to measure from yet |
| `card_nearestSite` (site, distance: String) | Nearest of your sites: {site}, {distance} |
| `card_chamberChecked` (date: String) | Checked {date} |
| `card_chamberDirectory` | Chamber directory |
| `legend_wished` (plural) | {count} wished site / {count} wished sites |
| `legend_wishedNoPosition` (plural) | {count} wished site has no position / {count} wished sites have no position |
| `card_wishPlanned` | Planned |
| `legend_undived` (plural) | {count} site not dived / {count} sites not dived |
| `card_notDivedYet` | Not dived yet |
| `card_onWishList` | On a wish list |
| `legend_landmarksZoom` (plural) | Zoom in to see {count} landmark / Zoom in to see {count} landmarks |
| `card_depth` (depth: String) | Depth: {depth} |
| `card_bearing` (bearing: String) | Bearing: {bearing} |

Reused as they are: `insights_map_sizeBy`, `insights_map_card_dives`, `insights_chart_viewDives`, `speciesMap_card_openSite`, `insights_map_legend_none`, `insights_map_semantics_mark`, `insights_map_semantics_area`, `enum_safetySeverity_*`, `safetyRuleLabel`, `incidentCategoryLabel`, `incidentSeverityLabel`, `siteFeatureTypeLabel`, the `emergencyCard_chamber*` strings.

- [ ] **Step 1: Failing test.** In `map_data_colors_test.dart` change the pins to `hasLength(19)` and `hasLength(20)`, and add `the severity tones of a layer run light to dark` (the three incident tones and the three finding tones each have strictly rising contrast against the outline). Run `flutter test test/core/theme/map_data_colors_test.dart`. Expected: FAIL on the lengths.
- [ ] **Step 2:** Add the ten hues and their `layerHues` entries. Run the test. Expected: PASS.
- [ ] **Step 3:** Add the enum value and the panel case. Add the strings to all 12 ARB files with a Python script (`python3.14`, UTF-8, `newline=''`), every locale translated, every plural with the forms its language needs. Run `flutter gen-l10n`.
- [ ] **Step 4:** Run `flutter test test/l10n/arb_parity_test.dart test/l10n/untranslated_english_values_test.dart test/l10n/arb_no_duplicate_keys_test.dart test/l10n/arabic_plural_categories_test.dart test/l10n/plural_singular_interpolates_argument_test.dart test/l10n/plural_zero_count_test.dart test/l10n/english_cylinder_terminology_test.dart test/l10n/arb_diacritics_test.dart test/l10n/german_informal_address_test.dart`. Expected: PASS. Then `flutter analyze lib/features/insights lib/core/theme`. Expected: no issues.
- [ ] **Step 5:** Commit `feat(insights): strings, colours and the Places section for the map's places layers`.

---

### Task 2: Marks and places around a site

**Files:**
- Modify: `lib/features/insights/presentation/map/layers/map_mark.dart`
- Create: `lib/features/insights/presentation/map/layers/map_option_switch.dart`
- Test: `test/features/insights/presentation/map/map_mark_test.dart`

**Interfaces (produces):**

- `enum MapMarkShape { diamond, square, ring, triangleDown, triangleUp, glyph, hexagon, pill, pentagon, cross, star, dotRing }`.
  - `hexagon`: flat-topped regular hexagon. `pill`: a stadium the full width and 70% of the height, centred; its `label` is drawn inside (`_labelInside` includes it). `pentagon`: a house, roof apex at top centre, walls from 40% of the height down. `cross`: a plus whose arms are a third of the side. `star`: five points, inner radius 45% of the outer. `dotRing`: a solid ring (band `max(2, w * 0.14)`) over the white outline band, with a filled dot of 22% of the side at its centre.
- `MapMark` gains `final bool hollow` (default false): the shape is filled with `MapDataColors.outline` and edged in `color`, over a wider edge in the outline colour (the selection colour when selected). Used for chambers not confirmed for divers.
- `MapMarkSlot` gains three places, each starting `_farInset = 62` from the position's axis:
  - `incidents(Size box)`: far above left, centre at `(-(_farInset + w/2), -(gap + h/2))`.
  - `findings(Size box)`: far below left, centre at `(-(_farInset + w/2), gap + h/2)`.
  - `wishes(Size box)`: far below right, centre at `(_farInset + w/2, gap + h/2)`.
  The doc diagram is redrawn with the three new places.
- `Widget mapOptionSwitch(BuildContext context, {required Key key, required String label, required bool value, required ValueChanged<bool> onChanged})`: a dense `SwitchListTile` with `Spacing.s16` horizontal padding, for a layer's on/off option under its switch.

- [ ] **Step 1: Failing tests** in `map_mark_test.dart`:
  - Add `incidents`, `findings`, `wishes` (and `tracks`, which was never in the map) to `placed`, with a 38 px square for marks. `no two places overlap, at the largest sizes` and `every place leaves the position and the smallest site bubble clear` then cover them.
  - `the places stay apart at twice the text size`: rebuild `placed` with `MapLabelMark.extentFor(const TextScaler.linear(2))` for the records and trips boxes; no pair overlaps.
  - `a pill carries its count inside and a hexagon as a corner badge` (find the label text; for the pill it is a descendant of the painted box, for the hexagon it sits in the `Positioned` badge).
  - `a hollow mark paints and keeps its tap target` (pump a hollow cross with an `onTap`, tap it, expect the callback and no exception) and `every shape paints without error at 12, 22 and 40 px, filled and hollow` (loop `MapMarkShape.values`, expect no exception).
  Run `flutter test test/features/insights/presentation/map/map_mark_test.dart`. Expected: FAIL (the getters do not exist).
- [ ] **Step 2:** Implement the shapes, `hollow`, the three places and `mapOptionSwitch`. If `no two places overlap` fails, widen `_farInset` until it holds at both text sizes; nothing else moves.
- [ ] **Step 3:** Run the test file. Expected: PASS.
- [ ] **Step 4:** Commit `feat(insights): mark shapes and places for the map's places layers`.

---

### Task 3: Domain rules and row types

**Files:**
- Create: `lib/features/insights/domain/map/map_safety_records.dart`, `map_place_records.dart`, `map_chamber_records.dart`
- Test: `test/features/insights/domain/map/map_safety_records_test.dart`, `map_place_records_test.dart`, `map_chamber_records_test.dart`

**Interfaces (produces):**

`map_safety_records.dart` (imports `IncidentCategory`, `IncidentSeverity` from `features/safety/domain/entities/incident.dart` and `SafetySeverity` from `features/dive_log/domain/entities/safety_finding.dart`):

```dart
class MapIncident { const MapIncident({required this.id, required this.occurredAt,
    required this.category, required this.severity, this.diveId, this.siteId,
    this.siteName, this.position}); }            // position null: unplaced
class MapIncidentSite { final String siteId, name; final LatLng position;
    final List<MapIncident> incidents;           // newest first
    IncidentSeverity get worst; int get count; }
class MapIncidents { const MapIncidents(this.sites, this.unplaced);
    static const empty; final List<MapIncidentSite> sites; final int unplaced; }
MapIncidents groupIncidentSites(List<MapIncident> incidents);
IncidentSeverity worstIncidentSeverity(Iterable<IncidentSeverity> all);   // minor when empty

class MapFindingCount { final String ruleId; final SafetySeverity severity; final int count; }
class MapFindingSite { final String siteId, name; final LatLng position;
    final List<MapFindingCount> counts; final int dives, divesAboveInfo;
    int total({required bool includeInfo});
    int diveCount({required bool includeInfo});
    SafetySeverity? worst({required bool includeInfo});       // null when total is 0
    List<(String? ruleId, int count)> byRule(Set<String> knownRuleIds,
        {required bool includeInfo}); }   // most first; unknown ids summed last under a null id
class MapSafetyFindings { final List<MapFindingSite> sites;
    final int unplacedDives, unplacedDivesAboveInfo, unreviewedDives;
    static const empty;
    List<MapFindingSite> drawn({required bool includeInfo});  // total > 0
    int unplaced({required bool includeInfo}); }
SafetySeverity? worstFindingSeverity(Iterable<SafetySeverity> all);
```

`map_place_records.dart`:

```dart
enum MapFillMix { air, nitrox, oxygen, trimix, heliox, unknown }
MapFillMix fillMixOf({double? o2, double? he, double? analyzedO2, double? analyzedHe});
enum MapCentreSizeBy { dives, fills, same }
class MapDiveCentre { final String id, name; final LatLng position; final int dives;
    final DateTime? firstDive, lastDive; final int fills;
    final Map<MapFillMix, int> fillsByMix;
    double sizeValue(MapCentreSizeBy by); }      // same: 0
class MapDiveCentres { final List<MapDiveCentre> centres;
    final int noPosition, fillsNoCentre; final bool hasPassportFills; static const empty; }
class MapSitePoint { final String siteId, name; final LatLng position; }
class MapWishTrip { final String tripId, name; final DateTime? start, end; final bool planned; }
class MapWishSite { final String siteId, name; final LatLng position;
    final List<MapWishTrip> trips; }             // soonest first, undated last
class MapWishes { final List<MapWishSite> sites; final int noPosition; static const empty; }
class MapUndivedSite { final String siteId, name; final LatLng position;
    final String? place; final bool wished; }    // place: region, else country
class MapLandmark { final String id, siteId, siteName, typeName, name; final LatLng position;
    final double? bearingDeg, depthMeters; final String notes; }
const double kLandmarkMinZoom = 14;
```

`fillMixOf` rule: use the ordered pair when either `o2` or `he` is non-null, else the analysed pair; a null helium is 0. No oxygen and no helium: `unknown`. Helium above 0: `heliox` when oxygen is non-null and oxygen plus helium is at least 99.5, else `trimix`. Otherwise by oxygen: at least 99 `oxygen`; above 21 `nitrox`; 20 to 21 inclusive `air`; anything else (below 20 with no helium, above 100, negative) `unknown`.

`map_chamber_records.dart` (imports `EmergencyChamber`, `ChamberCapability`, `DistanceUnit`, `distanceMeters`, `GeoPoint`):

```dart
const List<double> kChamberRingsKm = [50, 100, 250];
const List<double> kChamberRingsMiles = [30, 60, 150];
List<double> chamberRingMeters(DistanceUnit unit);           // miles * 1609.344
bool chamberTreatsDivers(EmergencyChamber c);                // !isBuiltIn, or divingEmergency, or hyperbaricUnit
class MapChamber { final EmergencyChamber chamber; final LatLng position;
    final bool treatsDivers; final MapSitePoint? nearestSite; final double? nearestSiteMeters;
    String get key => chamber.id; }
class MapChambers { final List<MapChamber> chambers;
    final int noPosition, sitesBeyond, siteCount; static const empty; }
MapChambers selectMapChambers({required List<EmergencyChamber> chambers,
    required List<MapSitePoint> sites, required double outerMeters});
List<List<LatLng>> chamberRingLines(LatLng centre, double radiusMeters, {int segments = 72});
```

`selectMapChambers` rule (the spec's three): from the chambers with a usable position, draw one that is within `outerMeters` of any site, or is the nearest diver-treating chamber to any site, or is not built in. `noPosition` counts chambers without a usable position. `sitesBeyond` counts sites whose nearest diver-treating chamber is farther than `outerMeters` (or that have none). Each drawn chamber carries its nearest site and that distance (null with no sites). Order: by chamber id.

`chamberRingLines`: `segments` points at equal bearings (latlong2 `Distance().offset`), closed, then split wherever two consecutive points differ by more than 180 degrees of longitude: each piece ends on the date line at the latitude interpolated between the two points, and the next piece starts there on the other side. One line when the ring does not cross.

- [ ] **Step 1: Failing tests.**
  - `map_safety_records_test.dart`: `reports group by site, newest first, with the worst severity`; `a report with no position is unplaced`; `totals and dive counts follow the info switch` (a site with 2 info, 1 caution on 2 dives, 1 above info: total 1 and 3, dives 1 and 2); `worst is null when the floor leaves nothing`; `unknown rules merge into Other` (`byRule({'rapidAscent'}, includeInfo: true)` on counts for rapidAscent 3, futureRule 2, otherFuture 1 gives `[('rapidAscent', 3), (null, 3)]`); `drawn drops a site the floor empties`.
  - `map_place_records_test.dart`: `fillMixOf` table: (21, null) air; (20, 0) air; (21.1, 0) nitrox; (32, 0) nitrox; (99, 0) oxygen; (100, 0) oxygen; (18, 45) trimix; (20, 80) heliox; (null, 30) trimix; (null, null, analysed 32, 0) nitrox; all null unknown; (0, 0) unknown; (120, 0) unknown; (15, 0) unknown; ordered pair wins over analysed. `sizeValue` per choice.
  - `map_chamber_records_test.dart`: `ring radii in both units` (km: 50000, 100000, 250000; miles: 48280.32, 96560.64, 241401.6); `a chamber inside the outer ring is drawn and one outside is not` (at 249 km and 251 km); `a remote site still gets its nearest chamber that treats divers` (a nearer elective one is not chosen and, being out of range, not drawn); `a hidden chamber is not in the list, so the next nearest is chosen` (caller passes the list without it); `a library-only site draws nothing` (no sites: only the diver's own chamber); `nearness is measured across the date line`; `a chamber without a usable position is counted` (null latitude, latitude 95, latitude with no longitude); `no sites and no usable chamber` (empty chambers list drawn, `noPosition` 1, `sitesBeyond` 0, `siteCount` 0, no throw); `sitesBeyond counts sites past the outer ring`; `every ring point is the radius away` (within 0.5%); `a ring that crosses the date line is split there` (centre (0, 179.5), 250 km: two or more lines, every longitude in -180..180, each inner end at 180 or -180); `a ring away from the date line is one closed line`.
  Run the three files. Expected: FAIL (files do not exist).
- [ ] **Step 2:** Implement the three files.
- [ ] **Step 3:** Run the three test files. Expected: PASS.
- [ ] **Step 4:** Commit `feat(insights): rules and row types for the map's places layers`.

---

### Task 4: Incident and finding reads

**Files:**
- Create: `lib/features/insights/data/repositories/insights_repository_map_safety.dart` (`part of`), add its `part` line to `insights_repository.dart`
- Create: `lib/features/insights/presentation/providers/insights_map_safety_providers.dart`
- Modify: `test/features/insights/data/repositories/map_test_seed.dart` (helpers `incident`, `finding`, `review`, `profile`), `test/core/database/dive_stats_scope_census_test.dart` (add the file)
- Test: `test/features/insights/data/repositories/insights_repository_map_safety_test.dart`

**Interfaces (produces):**

```dart
extension InsightsRepositoryMapSafety on InsightsRepository {
  Stream<void> watchMapSafetyChanges();   // incidents, diveSafetyFindings, diveSafetyReviews; debounced as watchMapRecordChanges
  Future<List<MapIncident>> getMapIncidents({String? diverId, DiveFilterState filter});
  Future<MapSafetyFindings> getMapSafetyFindings({String? diverId, DiveFilterState filter,
      Set<String> disabledRules = const {}});
  Future<List<String>> getMapFindingDiveIds({required String siteId, String? diverId,
      DiveFilterState filter, Set<String> disabledRules = const {}, bool includeInfo = false});
}
final mapIncidentsProvider = FutureProvider<MapIncidents>(...);          // groupIncidentSites of the read
final mapFindingsIncludeInfoProvider = StateProvider<bool>((ref) => false);
final mapSafetyFindingsProvider = FutureProvider<MapSafetyFindings>(...); // watches safetyReviewDisabledRulesProvider
```

- `getMapIncidents`: `incidents i LEFT JOIN dives dv ON dv.id = i.dive_id LEFT JOIN dive_sites s ON s.id = dv.site_id`, owner rule on `i`, selecting only id, occurred_at, category, severity, dive_id, the site's id and name, and its coordinates when `_siteOnMapSql('s')`. With a view filter on, add `AND` the `_hasDiveInScope('d.id = i.dive_id', diverId, filter)` clause (so a report with no dive is not returned); with none, every report is returned. Newest first, then id. Carries `stats-scope-exempt: a report is placed by its dive whether or not that dive counts in statistics`.
- Findings share one base: `dive_safety_findings f JOIN dives d ON d.id = f.dive_id WHERE f.dismissed_at IS NULL AND EXISTS (SELECT 1 FROM dive_safety_reviews r WHERE r.dive_id = d.id)`, `AND f.rule_id NOT IN (...)` when `disabledRules` is not empty, the diver clause and `_diveFilter(filter, alias: 'd')`. Four reads: counts per site, rule and severity (sites passing `_siteOnMapSql`); per site `COUNT(DISTINCT d.id)` and the same over `f.severity <> 'info'`; the two distinct dive counts where the dive has no site or one off the map; and unreviewed dives: dives in scope with `EXISTS (SELECT 1 FROM dive_profile_series ps WHERE ps.dive_id = d.id AND ps.is_primary = 1)` and no review row.
- `getMapFindingDiveIds`: the base at one site, `AND f.severity <> 'info'` unless `includeInfo`, distinct dive ids newest first, through `_diveIds`.
- Both providers tick on `watchInsightsChanges(filter: filter)` and `watchMapSafetyChanges()`.

- [ ] **Step 1: Failing tests** (in-memory database through `setUpTestDatabase`, rows through `MapTestSeed`):
  - Incidents: `a report is placed at its dive's site`; `a report with no dive, or whose dive has no site, has no position`; `another diver's report is not read and an unowned one is`; `under a filter only reports whose dive is in scope are read`; `with no filter a report on a dive excluded from statistics is still read`; `the narrative is not selected` (seed a narrative, assert the SQL text of the read does not contain `narrative` by reading the part file as a string, as the census test reads files).
  - Findings: `a finding counts on a reviewed dive in scope`; `a dismissed finding, one of a disabled rule and one on a dive with no review are not counted`; `a finding of an unknown rule is counted`; `an unknown severity text is read as info`; `counts sum to the dive list badge` (compare one dive's count with `getDiveSummaries(...).safetyFindingCount` for the same disabled set, info included); `dive counts are distinct dives, with and without info`; `findings on a dive with no site are counted as unplaced`; `unreviewed counts only dives with a profile and no review`; `the filter narrows every figure`; `getMapFindingDiveIds returns exactly the dives counted, for both settings of the switch`.
  Run `flutter test test/features/insights/data/repositories/insights_repository_map_safety_test.dart`. Expected: FAIL.
- [ ] **Step 2:** Implement the part file, the providers, the seed helpers and the census entry.
- [ ] **Step 3:** Run that file and `flutter test test/core/database/dive_stats_scope_census_test.dart`. Expected: PASS.
- [ ] **Step 4:** Commit `feat(insights): incident and safety finding reads for the map`.

---

### Task 5: Incidents layer

**Files:**
- Create: `lib/features/insights/presentation/map/layers/incidents_layer.dart`, `lib/features/insights/presentation/formatters/map_safety_labels.dart`
- Test: `test/features/insights/presentation/map/incidents_layer_test.dart`

**Interfaces:** Consumes `mapIncidentsProvider`, `MapMarkSlot.incidents`, `MapMarkShape.hexagon`. Produces `const String kIncidentsLayerId = 'incidents'`, `class IncidentsLayer extends InsightsMapLayer` (group `yourDives`), and in `map_safety_labels.dart`: `Color incidentTone(IncidentSeverity s)`, `Color findingTone(SafetySeverity s)`, `String findingSeverityLabel(AppLocalizations l10n, SafetySeverity s)`.

- Mark: hexagon, 22 px, `Icons.priority_high`, tone of the site's worst severity, count as a corner badge above one, key `incident_mark_<siteId>`. Merged: summed count, worst tone.
- Card: title the site's name; fact `card_reports(n)`; body one row per report (date, category, severity joined with `mapListJoin`), newest first, each opening `/incidents/<id>` under the same condition `incidents_list_page.dart` uses for its row tap (a view-only browser has no editor: the row is then not tappable); action Open site.
- Legend: a row per severity present, most serious first (`legend_labelCount(incidentSeverityLabel, n)`), note `legend_reportsUnplaced`. Empty when there are no sites and nothing unplaced.

- [ ] **Step 1: Failing tests:** `a hexagon is drawn per site in its worst tone, with a count above one`; `the card lists each report newest first and never shows a narrative` (the fixture type has no narrative field; assert the three rows' texts); `a report row opens that report`; `the legend has a row per severity present and counts what it could not place`; `with nothing to draw the legend says None in this view`; `a merged mark sums its sites and takes the worst tone`; `frame points are the sites' positions`. Run the file. Expected: FAIL.
- [ ] **Step 2:** Implement the layer and the labels file.
- [ ] **Step 3:** Run the file. Expected: PASS.
- [ ] **Step 4:** Commit `feat(insights): Incidents layer on the map`.

---

### Task 6: Safety findings layer

**Files:**
- Create: `lib/features/insights/presentation/map/layers/findings_layer.dart`
- Test: `test/features/insights/presentation/map/findings_layer_test.dart`

**Interfaces:** Consumes `mapSafetyFindingsProvider`, `mapFindingsIncludeInfoProvider`, `safetyReviewEnabledProvider`, `MapMarkSlot.findings`, `MapMarkShape.pill`, `mapOptionSwitch`, `findingTone`, `findingSeverityLabel`, `safetyRuleLabel`. Produces `kFindingsLayerId = 'findings'`, `class FindingsLayer`.

- With `safetyReviewEnabledProvider` false: the map layer draws nothing, the frame points are empty, and the legend is the title with the note `legend_findingsOff`.
- Mark: pill, 28 px, the count inside (`mapMarkCount`), tone of the worst counted severity, key `finding_mark_<siteId>`. Only `drawn(includeInfo:)` sites.
- Option: `mapOptionSwitch` keyed `insights_map_findingsIncludeInfo`.
- Card: title the site's name; fact `card_findingsOnDives(card_findings(total), diveCount)`; body a line per rule (`legend_labelCount(safetyRuleLabel(rule), n)`, unknown ids together as `findings_otherRule`, last); actions View dives (`openChartDives` with `getMapFindingDiveIds`, passing the switch and the disabled rules) and Open site. A site the floor empties returns `ClearMapSelection`.
- Legend: a row per severity present under the current floor, most severe first; notes `legend_unreviewed` and `legend_findingsNoSite` above zero.

- [ ] **Step 1: Failing tests:** `a pill shows the count of caution and significant findings`; `Include info-level adds the info findings and the sites that only have them`; `switching info-level off closes a card it emptied`; `the card names each rule with its count and puts unknown rules under Other`; `View dives asks for the dives of that site with the switch as it stands` (override the repository call through a fake opener, as the entry and exit card's test does); `with the safety review switched off nothing is drawn and the legend says so`; `the legend notes unreviewed dives and findings with no site`; `the tone is the muted one for the worst severity, never the incident red` (assert the mark colour is `MapDataColors.findingsSignificant`). Run the file. Expected: FAIL.
- [ ] **Step 2:** Implement the layer.
- [ ] **Step 3:** Run the file. Expected: PASS.
- [ ] **Step 4:** Commit `feat(insights): Safety findings layer on the map`.

---

### Task 7: Dive centres read and layer

**Files:**
- Create: `lib/features/insights/data/repositories/insights_repository_map_places.dart` (`part of`, plus the `part` line), `lib/features/insights/presentation/providers/insights_map_place_providers.dart`, `lib/features/insights/presentation/map/layers/dive_centres_layer.dart`
- Modify: `map_test_seed.dart` (helpers `diveCentre`, `trip`, `tripCylinder`, `fill`, `passportFill`), the census list
- Test: `test/features/insights/data/repositories/insights_repository_map_places_test.dart`, `test/features/insights/presentation/map/dive_centres_layer_test.dart`

**Interfaces (produces):**

```dart
extension InsightsRepositoryMapPlaces on InsightsRepository {
  Stream<void> watchMapPlaceChanges();   // tripCylinderEvents, tripCylinders, cylinderFills,
                                         // tripSiteWishes, siteFeatures, siteHides, siteShares
  Future<MapDiveCentres> getMapDiveCentres({String? diverId, DiveFilterState filter});
  Future<List<String>> getMapDiveCentreDiveIds({required String centreId, String? diverId,
      DiveFilterState filter});
}
final mapCentreSizeByProvider = StateProvider<MapCentreSizeBy>((ref) => MapCentreSizeBy.dives);
final mapDiveCentresProvider = FutureProvider<MapDiveCentres>(...);
```

- `getMapDiveCentres`: the diver's centres (`c.diver_id = ?`); per centre the dives in scope with `d.dive_center_id = c.id` (count, first and last date); fills from `trip_cylinder_events e JOIN trip_cylinders tc ON tc.id = e.trip_cylinder_id JOIN trips t ON t.id = tc.trip_id` where `e.kind = 'fill'` and the trip is visible to the diver (`VisibilityFilter.sqlFragment`, kind trip), grouped by centre and the four mix columns and classified with `fillMixOf`. With a view filter on, a fill counts only when a dive in scope exists whose `trip_id` is the fill's trip, one of its side trips (`sideTripIdsSql('t.id')`) or its parent (`validParentIdSql('t.id')`). Drawn: with no view filter every centre with a usable position; with one, centres with at least one dive or fill counted. `noPosition`: centres that would be drawn but have no usable position. `fillsNoCentre`: counted fills with a null centre. `hasPassportFills`: `EXISTS` a `cylinder_fills` row under the owner rule `diver_id = ? OR diver_id IS NULL`. Fills naming a centre that is not the diver's are ignored.
- Provider ticks on `watchInsightsChanges(filter: filter)` and `watchMapPlaceChanges()`.
- Layer: `kDiveCentresLayerId = 'diveCentres'`, group `places`. Mark: pentagon on its own position, side `2 * bubbleRadius(value, max, min: 9, max: 18)` for Dives and Gas fills and 22 for Same size, no count on one centre, key `centre_mark_<id>`; a merged mark shows how many centres it holds. Option: `sitesOptionField(context, l10n.insights_map_sizeBy, DropdownButton<MapCentreSizeBy>)` keyed `insights_map_centreSizeBy`. Card: title the name; facts `card_divesYears(insights_map_card_dives(n), years)` (one year when first and last match, else `card_yearRange`; left out with no dives) and `card_fillsByMix(card_fills(n), mixes)` (mixes most first through the `fillMix_*` strings; left out with no fills); actions View dives and Open centre (`/dive-centers/<id>`). Legend: a pentagon swatch with `legend_centres(n)`; notes: the size meaning for Dives and Gas fills, `legend_centresNoPosition`, and with Gas fills chosen `legend_fillsNoCentre` above zero and `legend_passportFills` when the diver has any.

- [ ] **Step 1: Failing repository tests:** `with no filter every centre with a position is read, one with no dives included`; `dives are counted in scope, with their first and last date`; `fills are counted by mix from the trip ledger`; `an adjustment is not a fill`; `a fill on a trip the diver cannot see is not counted`; `under a filter a fill counts only when its trip, a side trip or its parent has a dive in scope`; `under a filter a centre with neither is dropped`; `a centre with a bad position is counted, not drawn` (latitude 95; latitude with no longitude); `fills naming no centre are counted apart`; `a cylinder's own fills only raise the flag`; `another diver's centre is not read`; `getMapDiveCentreDiveIds returns the dives counted`. Run the file. Expected: FAIL.
- [ ] **Step 2:** Implement the read, stream and providers. Run the repository test and the census test. Expected: PASS.
- [ ] **Step 3: Failing layer tests:** `a pentagon is drawn per centre and sized by dives`; `Size by Gas fills resizes the marks and Same size makes them equal`; `a centre with no dives keeps the smallest size`; `the card gives the dives with their years and the fills by mix`; `a card with one year shows one year`; `the legend counts centres and, with Gas fills, the fills it could not place`; `a merged mark shows how many centres it holds`; `five hundred centres build and merge` (fewer drawn marks than centres, no exception). Run the file. Expected: FAIL.
- [ ] **Step 4:** Implement the layer. Run the file. Expected: PASS.
- [ ] **Step 5:** Commit `feat(insights): Dive centres layer on the map`.

---

### Task 8: Emergency chambers layer

**Files:**
- Modify: `lib/features/insights/data/repositories/insights_repository_map_places.dart` (`getMapChamberSites`, the private standing-wish clause), `insights_map_place_providers.dart`, `map_test_seed.dart` (helper `wish`)
- Modify: `lib/features/safety/presentation/widgets/chamber_tile.dart` (make the two label helpers public: `chamberCapabilityLabel`, `chamberAvailabilityLabel`)
- Create: `lib/features/insights/presentation/map/layers/chambers_layer.dart`, `chamber_rings.dart`
- Test: add to `insights_repository_map_places_test.dart`; create `test/features/insights/presentation/map/chambers_layer_test.dart`

**Interfaces (produces):**

```dart
// in the places part
({String sql, List<Object?> params}) _standingWishExists(String siteAlias, String? diverId);
Future<List<MapSitePoint>> getMapChamberSites({String? diverId});
// providers
final mapChamberRingsProvider = StateProvider<bool>((ref) => true);
final mapChambersProvider = FutureProvider<MapChambers>(...);
```

- A **standing wish** (used here and in Tasks 9 and 10): a `trip_site_wishes w` row with `w.checked_off_at IS NULL`, on a trip `t` (`t.id = w.trip_id`) visible to the diver, with no dive `d` of the diver at that site where `tripDivesScopeSql('d', 't.id')` and `NOT diveUndivedSql('d')`. This is the trip page's rule (`tripSiteWishStatus`) for the wish's own trip, not the statistics scope; every use carries `stats-scope-exempt: the trip page's dived rule`.
- `getMapChamberSites`: visible sites passing `_siteOnMapSql` that have any dive of the diver (`stats-scope-exempt: a planned dive is a stake in the site`) or a standing wish. Not filtered.
- `mapChambersProvider`: bundled chambers from `EmergencyDataService.loadBundledChambers()` minus `settingsProvider.select((s) => s.hiddenChamberIds)`, plus `emergencyChamberRepositoryProvider.getUserChambers(diverId:)`; sites from `getMapChamberSites`; `selectMapChambers` with the outer radius of `chamberRingMeters(distanceUnit)`. It does not watch the Insights filter. Ticks: `watchInsightsChanges()`, `watchMapPlaceChanges()`, the chamber repository's `watchChanges()`.
- Layer: `kChambersLayerId = 'chambers'`, group `places`. Under the marks, when `mapChamberRingsProvider` is on, `ChamberRings` draws for each chamber with `treatsDivers` three dashed rings (`chamberRingLines`, a white casing under the `MapDataColors.chambers` stroke, alpha 1.0, 0.7, 0.45 outward) and a distance chip at the top of each ring, hidden while the ring's radius on screen is under 48 px. Mark: cross on its own position, 22 px, or `hollow` and 16 px when `!treatsDivers`; key `chamber_mark_<id>`; a merged mark shows how many chambers it holds.
- Card: title the name; facts city and country; body lines: capability (built-in only) and availability (when not empty) in the directory's words, `callNumber`, `card_nearestSite(name, formatGeoDistance(m))` when there is one, `card_chamberChecked(date)` for a built-in entry with `lastVerified`; action `card_chamberDirectory` opening `/settings/diver-profile/emergency-card/chambers`.
- Legend: a cross swatch with `legend_chambers(n)`; a ring swatch with `legend_rings` in the diver's unit; a hollow swatch `legend_chamberUnconfirmed` when any is drawn; notes always: `legend_straightLine`, `legend_chambersIncomplete`; then `legend_chambersNoPosition` and `legend_sitesBeyond(n, outer)` above zero, `legend_chambersNoSites` when `siteCount` is 0, and `legend_notFiltered` while `insightsFilterProvider` has an active filter. The block is never "None in this view" while it has notes to show.
- Frame points: every drawn chamber's position. Rings add none.

- [ ] **Step 1: Failing repository tests:** `a site with a logged dive, a planned dive or a standing wish is a site to measure from`; `a library site with none of them is not`; `a hidden site is not`; `a wish that is ticked off, or dived on its trip, does not make one`; `a wish with only a planned dive still stands`; `the filter is not an argument` (compile-level: the method takes none). Run the places repository test. Expected: FAIL.
- [ ] **Step 2:** Implement `_standingWishExists` and `getMapChamberSites`. Run. Expected: PASS.
- [ ] **Step 3: Failing layer tests** (chambers through `mapChambersProvider.overrideWith`, and one test through the real provider with `EmergencyDataService.setBundledChambersForTesting` and a reset in `addTearDown`): `a chamber that treats divers gets a cross and three rings`; `an elective chamber gets a smaller hollow cross and no rings`; `Distance rings off removes the rings and keeps the marks`; `rings are 30, 60 and 150 miles for a diver in miles` (legend text and ring count); `the card gives capability, the number to call, the nearest site and its distance in the diver's unit`; `a remote site's nearest chamber reads its long distance`; `the legend always carries both caveats`; `the legend counts sites beyond the outer ring`; `with nothing to measure from the legend says so`; `hiding a chamber in settings removes it` (real provider); `a filter adds the Not affected by the filter note and changes nothing else`. Run the file. Expected: FAIL.
- [ ] **Step 4:** Implement the providers, the public label helpers, the layer and the rings. Run the file and `flutter test test/features/safety/presentation/widgets/chamber_tile_test.dart` if it exists. Expected: PASS.
- [ ] **Step 5:** Commit `feat(insights): Emergency chambers layer with distance rings`.

---

### Task 9: Wish list layer

**Files:**
- Modify: the places part (`getMapWishes`), `insights_map_place_providers.dart` (`mapWishesProvider`)
- Create: `lib/features/insights/presentation/map/layers/wish_list_layer.dart`
- Test: add to the places repository test; create `test/features/insights/presentation/map/wish_list_layer_test.dart`

**Interfaces (produces):** `Future<MapWishes> getMapWishes({String? diverId})`; `final mapWishesProvider = FutureProvider<MapWishes>(...)` (not filtered; ticks on `watchInsightsChanges()` and `watchMapPlaceChanges()`); `kWishListLayerId = 'wishList'`, `class WishListLayer` (group `places`).

- `getMapWishes`: one row per standing wish whose site is visible to the diver, with the trip's id, name and dates and `planned` (a dive of the diver at the site on that trip's dives that is `diveUndivedSql`). Grouped by site in Dart; trips soonest first, undated last. Sites failing `_siteOnMapSql` are counted once each in `noPosition`.
- Mark: star, 22 px, `MapMarkSlot.wishes`, a count badge when the site is wished for on more than one trip, key `wish_mark_<siteId>`. Card: title the site; body a row per trip (name, `formatDateRange` when dated, `card_wishPlanned` when planned), each opening `/trips/<id>`; action Open site. Legend: star swatch with `legend_wished(n)`; notes `legend_wishedNoPosition` above zero and `legend_notFiltered` while a filter is on.

- [ ] **Step 1: Failing repository tests:** `a wish that stands is read with its trip`; `ticked off, or dived on the trip or one of its side trips, it is not`; `a dive excluded from statistics still meets the wish`; `a dive at the site on another trip does not`; `another diver's dive does not`; `only a planned dive leaves it standing and marks it planned`; `a site wished for on two trips has both, soonest first`; `a wish on a trip the diver cannot see, or for a site they hid, is not read`; `a wished site with no position is counted once`. Run. Expected: FAIL.
- [ ] **Step 2:** Implement the read and provider. Run. Expected: PASS.
- [ ] **Step 3: Failing layer tests:** `a star is drawn per wished site, with a count for more than one trip`; `the card lists the trips and marks a planned one`; `a trip row opens the trip`; `the legend counts sites and those with no position`; `a filter adds the Not affected by the filter note`. Run the file. Expected: FAIL.
- [ ] **Step 4:** Implement the layer. Run. Expected: PASS.
- [ ] **Step 5:** Commit `feat(insights): Wish list layer on the map`.

---

### Task 10: Sites not dived layer

**Files:**
- Modify: the places part (`getMapUndivedSites`), `insights_map_place_providers.dart` (`mapUndivedSitesProvider`)
- Create: `lib/features/insights/presentation/map/layers/undived_layer.dart`
- Test: add to the places repository test; create `test/features/insights/presentation/map/undived_layer_test.dart`

**Interfaces (produces):** `Future<List<MapUndivedSite>> getMapUndivedSites({String? diverId})`; `mapUndivedSitesProvider` (not filtered; ticks on `watchInsightsChanges()` and `watchMapPlaceChanges()`); `kUndivedLayerId = 'undived'`, `class UndivedLayer` (group `places`).

- `getMapUndivedSites`: visible sites passing `_siteOnMapSql` with no dive of the diver passing `DiveStatsScope.and(alias: 'd')` (the Sites page's "Not dived" rule, `SiteRepository._diveAggregatesBySite`), with `place` (region, else country) and `wished` (`_standingWishExists`). Ordered by name, then id.
- Mark: `dotRing`, 14 px, on its own position, key `undived_mark_<siteId>`; a merged mark shows how many sites it holds. Card: title the site; facts `place` when present, `card_notDivedYet`, `card_onWishList` when wished; action Open site. Legend: swatch with `legend_undived(n)`; note `legend_notFiltered` while a filter is on.

- [ ] **Step 1: Failing repository tests:** `a site with no dive is read`; `a site whose only dives are planned, drafts or excluded from statistics is read`; `a site with one counted dive is not`; `another diver's dive does not count`; `a hidden site and one with no position are not read`; `the count matches the Sites page` (compare with `SiteRepository().getSitesWithDiveCounts(diverId:)` filtered to zero dives and a usable position, on the same seed); `wished is set by a standing wish`. Run. Expected: FAIL.
- [ ] **Step 2:** Implement the read and provider. Run. Expected: PASS.
- [ ] **Step 3: Failing layer tests:** `a small ring is drawn per site and merged marks count their sites`; `the card says Not dived yet, where it is and whether it is wished for`; `the legend counts the sites`; `ten thousand sites build without a timeout` (pump once at zoom 3; no exception; fewer drawn marks than sites). Run the file. Expected: FAIL.
- [ ] **Step 4:** Implement the layer. If the ten-thousand test times out, hand `ClusteredMarksLayer` only the marks inside the camera's bounds padded by half a screen, in a small widget that reads the camera and keys `identity` on the bounds rounded to that padding. Run. Expected: PASS.
- [ ] **Step 5:** Commit `feat(insights): Sites not dived layer on the map`.

---

### Task 11: Landmarks layer

**Files:**
- Modify: the places part (`getMapLandmarks`), `insights_map_place_providers.dart` (`mapLandmarksProvider`, `mapLandmarksZoomedInProvider`)
- Create: `lib/features/insights/presentation/map/layers/landmarks_layer.dart`
- Test: add to the places repository test; create `test/features/insights/presentation/map/landmarks_layer_test.dart`

**Interfaces (produces):** `Future<List<MapLandmark>> getMapLandmarks({String? diverId, DiveFilterState filter})`; `mapLandmarksProvider` (filtered; ticks on `watchInsightsChanges(filter:)` and `watchMapPlaceChanges()`); `final mapLandmarksZoomedInProvider = StateProvider<bool>((ref) => false)`; `kLandmarksLayerId = 'landmarks'`, `class LandmarksLayer` (group `places`).

- `getMapLandmarks`: `site_features f JOIN dive_sites s ON s.id = f.site_id`, the feature's own coordinates in range. With no view filter: sites visible to the diver. With one: sites with a dive in scope (`EXISTS` over `dives d` with the diver clause and `_diveFilter`), no visibility clause.
- Map layer: an inner widget reads `MapCamera.of(context)`. Below `kLandmarkMinZoom` it draws nothing. From there up it builds a plain `MarkerLayer` of the features inside the camera's visible bounds: a 36 px marker holding `Transform.rotate(angle: bearing in radians)` over `SiteFeatureGlyph(typeName:)`, with the selection ring when selected, key `landmark_mark_<id>`, tap through `toggleMapSelection`. No merging. After a frame in which "zoomed in" changed, it writes `mapLandmarksZoomedInProvider`.
- Card: title the feature's name, or its type label when unnamed; facts the type label (when named), `card_depth(formatDepth)` and `card_bearing(formatBearing)` when present, the site's name; body the notes cut to two lines when not empty; action Open site.
- Legend: zoomed out with any landmark, the note `legend_landmarksZoom(n)`; zoomed in, a row per type present (`SiteFeatureGlyph` at 14 px, `legend_labelCount(siteFeatureTypeLabel, n)`). Frame points: every landmark's position.

- [ ] **Step 1: Failing repository tests:** `with no filter the features of every visible site are read`; `a hidden site's are not`; `under a filter only features of sites with a dive in scope are read`; `a feature with a bad position is left out`; `an unknown type name is read as it is`. Run. Expected: FAIL.
- [ ] **Step 2:** Implement the read and providers. Run, with the census test. Expected: PASS.
- [ ] **Step 3: Failing layer tests:** `nothing is drawn below zoom 14 and the legend says how many there are to see`; `from zoom 14 each feature in view is drawn with its type's glyph`; `a feature with a bearing is turned to it, whatever its type` (a wreck at 90 degrees: the `Transform`'s angle); `a feature outside the view is not built`; `an unknown type draws the generic marker`; `the card gives type, depth in the diver's unit, bearing, site and two lines of notes`; `an unnamed feature is titled by its type`; `zoomed in, the legend has a row per type present`. Run the file. Expected: FAIL.
- [ ] **Step 4:** Implement the layer. Run. Expected: PASS.
- [ ] **Step 5:** Commit `feat(insights): Landmarks layer on the map`.

---

### Task 12: Catalogue and the page

**Files:**
- Modify: `lib/features/insights/presentation/map/insights_map_catalogue.dart`
- Modify: `test/features/insights/presentation/map/insights_map_catalogue_test.dart`, `test/features/insights/presentation/pages/insights_map_page_layers_test.dart`

**Interfaces:** `kInsightsMapLayers` gains `IncidentsLayer()`, `FindingsLayer()` after `PlannedLayer()`, and after `PhotoDensityLayer()` a `// Places` block: `DiveCentresLayer()`, `ChambersLayer()`, `WishListLayer()`, `UndivedLayer()`, `LandmarksLayer()`.

- [ ] **Step 1: Failing tests.**
  - Catalogue: titles per group (Your dives ends `'Planned dives', 'Incidents', 'Safety findings'`; Places is `['Dive centres', 'Emergency chambers', 'Wish list', 'Sites not dived', 'Landmarks']`); group indexes `[0,0,0,0,0,0,0,0, 1,1,1,1, 2,2,2, 3,3,3,3,3]`; draw order `density, photoDensity, coverage, journey, trips, gpsTracks, chambers, undived, sites, routes, planned, diveCentres, sightings, wishList, photos, landmarks, entryExit, records, findings, incidents`; defaults still `{'sites'}`.
  - Page (the seven new providers added to `overrides()` with small fixtures at `_home`): `the panel lists four sections with their layers in order`; `each new layer adds its map layer and legend block when switched on and removes them when off` (loop the seven ids); `marks at one site keep their own tap targets` (Sites, Planned, Sightings, Records, Photos, Incidents, Safety findings and Wish list on at one position: each of the eight opens its own card); `the same at twice the text size` (`MediaQuery` text scaler 2); `on a 360 px phone a long chamber name and a long centre name do not overflow their cards`; `in a right-to-left locale the panel and a card lay out without overflow` (locale `ar`).
  Run both files. Expected: FAIL.
- [ ] **Step 2:** Register the layers. Fix what fails in the owning layer or shared file.
- [ ] **Step 3:** Run every test file this plan created or changed, one path per argument. Expected: PASS.
- [ ] **Step 4:** Commit `feat(insights): places layers join the map's catalogue`.

---

### Task 13: Finish

- [ ] **Step 1:** `dart format .` then `flutter analyze` (whole repo). Expected: no issues. `wc -l` on every file this plan touched: none past 800.
- [ ] **Step 2:** Scan the added lines (`git diff origin/main --unified=0`) for em-dashes and for non-ASCII outside the ARB translations; check no ARB value was written as a decoded escape by mistake.
- [ ] **Step 3:** After screenshots: add fixtures for the seven layers to the throwaway golden test, run with `STAGE=after`, and save the same four panel views as `01-map-panel-after*.png`, plus `02-map-places-after.png` and `-dark` (desktop, the seven layers on), `03-map-chambers-after.png` and `-phone` (rings and a chamber card), `04-map-findings-card-after.png`, `05-map-landmarks-after.png` (zoom 16 at one site), `06-map-centres-card-after-phone.png`. Delete `test/_pr_shots/`.
- [ ] **Step 4:** Update the spec with a short "Settled while building" list for anything that changed from it. `git status` shows only intended files; commit what is left.
