# Insights map step 3 (other records) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans (inline, chosen by the build-feature workflow) to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add ten layers to the Insights map (entry and exit points, records and extremes, planned dives, GPS tracks, underwater routes, underwater coverage, trips, species sightings, photos, photo density), each following the Insights filter through its record's dive (issue #6086, part of #5870).

**Architecture:** Each layer is one `InsightsMapLayer` in `kInsightsMapLayers` with its own light query, provider, drawing, legend block and card. Three shared pieces are generalised once: the layer contract gains a selection card and frame points, the page's site-only selection becomes one map-wide selection, and the panel gains two sections. Point layers share one clustered-marks widget and one mark widget; layers that belong at a site's position are offset with the marker's alignment.

**Tech Stack:** Flutter, Riverpod 3 (legacy `StateProvider`), Drift `customSelect`, flutter_map, flutter_map_marker_cluster.

**Spec:** `docs/design/specs/2026-12-23-insights-map-records-design.md` (step 1: `docs/design/specs/2026-12-18-insights-map-design.md`).

## As built

This plan is the record of how the work was laid out, not a description of
the code. Where the two differ the code and the spec are right; the spec's
"Settled while building" and "Settled in review" lists give the reasons.
What changed from the text below:

- **Wording.** The layer is "Underwater tracks" and the section "Tracks and
  trips". The strings are `insights_map_group_routesAndTrips` (value
  "Tracks and trips"), `insights_map_legend_trackStart`,
  `insights_map_card_openTrack` and `insights_map_legend_unplacedTracks`;
  there is no `legend_routeStart`, `card_openRoute` or `legend_noAnchor`.
  The code id of the layer is still `routes`.
- **Tap targets.** Marks are not padded to the minimum tap target. A mark's
  box is its shape plus a small margin (`MapMark.extentFor`), and marks
  that share a site sit in fixed places around it (`MapMarkSlot`), so a
  site bubble and every mark around it stay reachable.
- **Caps.** `kMapTrackLimit` and `kMapRouteLimit` are
  `kTracksOverviewLimit` (40), not 100.
- **Photos.** `buildMapPhotos` takes a `MapDiveScope` (the dives in scope
  and whether a filter narrowed them) from
  `InsightsRepository.getMapDiveScope`; `getInScopeDiveIds` is gone.
- **Planned dives.** `getMapPlannedSites` takes `now`; a site's `next` is
  its earliest plan from then on, or null.
- **Extremes.** No northernmost or southernmost when every dive is at one
  latitude.
- **Frame points.** Photo density and Underwater coverage report them.
- **Draw order.** Underwater tracks draw at 31, above the site bubbles.

## Global Constraints

- **In scope** means `_diveFilter(filter, alias: 'd')` plus `AND d.diver_id = ?` when a diver is given, exactly as `getSiteMapAggregates` builds it.
- **Records that can exist without a dive** (photos, GPS tracks, routes, trips): drawn when `!filter.hasActiveFilters`, else only with at least one in-scope dive.
- **Planned dives** read `diveUndivedSql('d')`, the diver clause and `_viewFilterOnly(filter, alias: 'd')`. Never `DiveStatsScope`.
- **Drawable position:** both coordinates non-null and in range; reuse `_siteOnMapSql` for sites. A GPS fix must also pass `isPlausibleFix` (`lib/features/media/data/services/gps_fix.dart`).
- Providers follow `insights_map_providers.dart`: watch `insightsRepositoryProvider`, `currentDiverIdProvider`, `insightsFilterProvider`; `ref.invalidateSelfWhen(repository.watchInsightsChanges(filter: filter))`; `retainFor(ref, const Duration(minutes: 5))`; `await awaitInsightsFilterCaches(ref)`.
- Tables `watchInsightsChanges` does not follow: the tracks, routes and trips providers also tick on `watchMapRecordChanges()` (Task 7), and the photos provider on `MediaLibraryRepository.watchMapChanges()`.
- A layer that is off watches nothing: all `ref.watch` calls live in widgets the layer builds, or in `watchFramePoints`, which the page calls only for layers that are on.
- Units through `unitFormatterProvider`. Colours from `MapDataColors` / `MapTrackColors`, spacing from `Spacing`, type from the theme; no literals (`docs/developer/ui-conventions.md`).
- All strings in all 12 ARB files (ar, de, en, es, fr, he, hu, it, ja, nl, pt, zh), then `flutter gen-l10n`. ARB files are feature-grouped: insert after the last existing `insights_map_` key in each file. Arabic plurals need `two`, `few` and `many` branches.
- No em-dashes anywhere. Files under 800 lines. Paths via `p.join` in tests. Tests restore any global state.
- Dive times are wall-clock-as-UTC epoch ms. `gps_tracks` times are the same convention in ms; `nav_tracks.start_time` likewise.
- Run only the test files a task names, by path. Never `--build-filter` with build_runner.
- Commit after each task: `feat(insights): <task summary>`. No attribution lines.

## Review Focus

1. A route with an anchor but fewer than two drawable samples (`navTrackDrawnPoints` returns empty): the glyph still shows at the anchor, no line, no exception. (Task 8 test `an anchored route with no drawable samples keeps its glyph`.)
2. A GPS track whose geometry comes back empty (deleted between the list read and the geometry read, or zero points): it is skipped, counted in neither the drawn nor the capped figure, and the layer still draws the rest. (Task 7 test `a track with no geometry is skipped`.)
3. A selected mark whose record leaves the data (filter change, delete, layer data reload): the card closes and the legend returns; no card for a stale key. (Task 2 test `a selection whose key is gone clears itself`.)
4. A photo whose own GPS is 0, 0 and whose dive has a site: it sits at the site, not in the Gulf of Guinea, and joins that site's spot. (Task 11 test `an implausible own fix falls through to the dive's site`.)
5. A species picked in the sightings layer that the next filter removes from scope: the layer falls back to All species and says so by showing the All species label, not an empty map. (Task 10 test `a picked species that leaves scope falls back to all`.)

---

### Task 0: Before screenshots

**Files:** Create (uncommitted, deleted in Task 13): `test/_pr_shots/insights_map_shots_test.dart`

- [ ] **Step 1:** Write a throwaway golden test that pumps `InsightsMapPage(embedded: true)` with the provider overrides `insights_map_page_test.dart` uses (three sites, tiles from `serveFakeHost`), loads Roboto and MaterialIcons from the SDK's `bin/cache/artifacts/material_fonts` with `FontLoader`, and writes goldens at 1400x900 and 390x844 (devicePixelRatio 2) for light and dark, named by `--dart-define=STAGE=before|after`.
- [ ] **Step 2:** Run it with `--update-goldens --dart-define=STAGE=before`; copy the four PNGs to the scratchpad as `01-map-before.png`, `01-map-before-dark.png`, `01-map-before-phone.png`, `01-map-before-phone-dark.png`. Never commit this folder.

---

### Task 1: Strings and colours

**Files:**
- Modify: `lib/l10n/arb/app_*.arb` (12 files), generated `app_localizations*.dart`
- Modify: `lib/core/theme/map_data_colors.dart`
- Test: `test/core/theme/map_data_colors_test.dart` (create if absent)

**Interfaces (produces):**

`MapDataColors` gains fixed hues, each distinct from `single` (0xFFD81B60) and from each other: `entryExit`, `records`, `planned`, `gpsTrack`, `underwaterRoute`, `coverage`, `trips`, `sightings`, `photos`.

English strings (key suffix after `insights_map_`):

| Key | English |
| --- | --- |
| `group_routesAndTrips` | Routes and trips |
| `group_lifeAndPhotos` | Life and photos |
| `layer_entryExit` | Entry and exit points |
| `layer_records` | Records and extremes |
| `layer_planned` | Planned dives |
| `layer_gpsTracks` | GPS tracks |
| `layer_routes` | Underwater routes |
| `layer_coverage` | Underwater coverage |
| `layer_trips` | Trips |
| `layer_sightings` | Species sightings |
| `layer_photos` | Photos |
| `layer_photoDensity` | Photo density |
| `legend_none` | None in this view |
| `legend_loadFailed` | Couldn't load this layer |
| `legend_capped` (shown, total: int) | Showing the newest {shown} of {total} |
| `semantics_mark` (layer, detail: String) | {layer}, {detail} |
| `semantics_area` (count: int) | {count} in this area |
| `legend_entry` | Entry |
| `legend_exit` | Exit |
| `legend_drift` | Drift from entry to exit |
| `legend_fixCount` (fixed, total: int) | {fixed} of {total} dives have a GPS fix |
| `card_drift` (distance: String, bearing: int) | Drift: {distance} at {bearing}° |
| `card_openDive` | Open dive |
| `record_northernmost` | Northernmost dive |
| `record_southernmost` | Southernmost dive |
| `record_highestAltitude` | Highest altitude |
| `record_short_deepest` | Deepest |
| `record_short_longest` | Longest |
| `record_short_coldest` | Coldest |
| `record_short_warmest` | Warmest |
| `record_short_shallowest` | Shallowest |
| `record_short_first` | First dive |
| `record_short_last` | Latest dive |
| `record_short_northernmost` | Northernmost |
| `record_short_southernmost` | Southernmost |
| `record_short_highestAltitude` | Highest |
| `record_flag` (record, value: String) | {record} {value} |
| `record_more` (count: int) | +{count} |
| `cluster_records` (count: int, plural) | {count} record / {count} records |
| `legend_recordsOffMap` (names: String) | Not on the map: {names} |
| `card_planned` (count: int, plural) | {count} planned dive / {count} planned dives |
| `card_nextPlanned` (date: String) | Next: {date} |
| `legend_plannedOffMap` (count: int, plural) | {count} planned dive isn't on the map / {count} planned dives aren't on the map |
| `legend_trackStart` | Start of a track |
| `card_openTrack` | Open track |
| `legend_routeStart` | Start of a route |
| `legend_noAnchor` (count: int, plural) | {count} route has no anchor / {count} routes have no anchor |
| `card_openRoute` | Open route |
| `card_distance` (distance: String) | Distance: {distance} |
| `card_deepest` (depth: String) | Deepest: {depth} |
| `legend_coverageOnce` | Passed once |
| `legend_coverageMore` | Passed more than once |
| `legend_coverageWidth` (width: String) | Within {width} of each route |
| `legend_coverageZoom` | Zoom in to a site to see it |
| `legend_tripName` | Trip |
| `legend_tripRoute` | Liveaboard route |
| `legend_tripsOffMap` (count: int, plural) | {count} trip isn't on the map / {count} trips aren't on the map |
| `cluster_trips` (count: int, plural) | {count} trip / {count} trips |
| `card_openTrip` | Open trip |
| `sightings_species` | Species |
| `sightings_all` | All species |
| `card_sightings` (count: int, plural) | {count} sighting / {count} sightings |
| `card_seenOnDives` (count: int, plural) | Seen on {count} dive / Seen on {count} dives |
| `card_moreSpecies` (count: int) | and {count} more |
| `legend_sightingsOffMap` (count: int, plural) | {count} sighting isn't on the map / {count} sightings aren't on the map |
| `card_photos` (count: int, plural) | {count} photo / {count} photos |
| `legend_photoSpot` | Photos taken here |
| `legend_photosOffMap` (count: int, plural) | {count} photo has no position / {count} photos have no position |
| `legend_photoDensityLow` | Fewer photos |
| `legend_photoDensityHigh` | More photos |

Reused, not added: the Records page's seven record titles (`insights_records_*`), the site card's View dives and Open site strings, `diveLog_error_retry`.

- [ ] **Step 1: Write the failing test** `map_data_colors_test.dart`: `layer hues are distinct from each other and from the single colour` (the nine new colours plus `single` form a set of ten), and `every layer hue is opaque`.
- [ ] **Step 2:** Run it. Expected: compile failure on the missing constants.
- [ ] **Step 3:** Add the nine hues. Pick them out of the blues of water and satellite imagery where the mark is a fill (orange, amber, green, violet, teal-free), and check each against white outline contrast.
- [ ] **Step 4:** Add the keys to `app_en.arb` after the last `insights_map_` key, with `@` metadata for every placeholder; translate into the other 11 files at the same anchor. Run `flutter gen-l10n`.
- [ ] **Step 5:** Run `flutter test test/core/theme/map_data_colors_test.dart`. Then run the l10n guard files that read new strings, each by its own path (never the folder): list them with `ls test/l10n` and pick the ARB parity, Arabic plural, German du, kept-English and Spanish homograph guards. Expected: pass.
- [ ] **Step 6:** Commit.

---

### Task 2: Layer contract, selection, framing, panel sections

**Files:**
- Modify: `lib/features/insights/presentation/map/insights_map_layer.dart`
- Create: `lib/features/insights/presentation/map/insights_map_selection.dart`
- Create: `lib/features/insights/presentation/map/insights_map_frame_points.dart`
- Modify: `insights_map_panel.dart`, `insights_map_catalogue.dart`, `layers/sites_layer.dart`, `layers/density_layer.dart`, `layers/journey_layer.dart`, `pages/insights_map_page.dart`, `providers/insights_map_providers.dart`
- Test: `test/features/insights/presentation/map/insights_map_selection_test.dart` (new), `insights_map_catalogue_test.dart`, `pages/insights_map_page_test.dart`

**Interfaces (produces):**

```dart
enum InsightsMapLayerGroup { yourDives, routesAndTrips, lifeAndPhotos }

// InsightsMapLayer gains:
/// The card for this layer's mark [key], or null when it has no cards.
Widget? buildSelectionCard(BuildContext context, String key) => null;
/// The positions this layer draws now; null while loading.
List<LatLng>? watchFramePoints(WidgetRef ref) => const [];
```

```dart
// insights_map_selection.dart
class InsightsMapSelection { // value equality on both fields
  const InsightsMapSelection(this.layerId, this.key);
  final String layerId; final String key;
}
final selectedMapItemProvider = StateProvider<InsightsMapSelection?>((ref) => null);
/// Selects the mark, or clears it when it is already selected.
void toggleMapSelection(WidgetRef ref, String layerId, String key);
/// Whether exactly this mark is selected; rebuilds only on its own change.
ProviderListenable<bool> isMapItemSelected(String layerId, String key);
/// Returned by a layer's card when its key is no longer in loaded data:
/// clears the selection after this frame and draws nothing.
class ClearMapSelection extends ConsumerStatefulWidget { const ClearMapSelection({super.key}); }
```

```dart
// insights_map_frame_points.dart
/// The union of the frame points of [layers]; null while any is loading.
List<LatLng>? watchEnabledFramePoints(WidgetRef ref, List<InsightsMapLayer> layers);
```

`selectedMapSiteIdProvider` is removed. `SitesLayer.buildSelectionCard(context, siteId)` returns a consumer that finds the site in `siteMapSitesProvider` (falling back to `siteMapAggregatesProvider`) and returns `SiteMapCard`, or `ClearMapSelection` once data has loaded without it. Sites, Density and Journey return the site aggregates' positions from `watchFramePoints`.

Page behaviour:
- The card slot shows `layer.buildSelectionCard(context, selection.key)` for the selection's layer when that layer is on and returns non-null; otherwise the legend.
- Map `onTap`, filter change and diver change clear `selectedMapItemProvider`. `ref.listen(enabledInsightsMapLayersProvider)` clears it when its layer is no longer on.
- `onFitAll` frames `watchEnabledFramePoints` (does nothing when null or empty). The automatic refit still frames site aggregates.
- The empty-state card needs: no sites, frame points loaded (non-null) and empty.
- Panel headings for the two new groups (`insights_map_group_routesAndTrips`, `insights_map_group_lifeAndPhotos`). A group with no layers shows no heading.

- [ ] **Step 1: Write the failing tests.**
  - `insights_map_selection_test.dart`: `toggle selects, then clears the same mark`; `toggle on another mark replaces the selection`; `isMapItemSelected is true only for its own layer and key` (same key under another layer id is false); `a selection whose key is gone clears itself` (pump `ClearMapSelection` under a scope with a selection; after a frame the provider is null).
  - `insights_map_catalogue_test.dart`: `every layer's draw order is distinct` (the three headings are asserted in Task 12, once each section has a layer).
  - `insights_map_page_test.dart`: replace uses of `selectedMapSiteIdProvider` with `selectedMapItemProvider`; add `switching Sites off closes a site card` (existing behaviour, new provider), `fit-all frames the sites when only Dive density is on`, `the empty state waits for frame points`.
- [ ] **Step 2:** Run the three files. Expected: compile failures.
- [ ] **Step 3:** Implement the contract, the selection file, the frame-points helper, and move the Sites layer and the page onto them. Keep `insights_map_page.dart` under its current size by putting the card-slot choice in a small private widget in `insights_map_selection.dart` (`InsightsMapSelectionSlot`, taking the legend as its fallback child).
- [ ] **Step 4:** Run the three test files. Expected: pass. `flutter analyze lib/features/insights test/features/insights`. Expected: no issues.
- [ ] **Step 5:** Commit.

---

### Task 3: Shared mark, clustered layer, legend block, card

**Files:**
- Create: `lib/features/insights/presentation/map/layers/map_mark.dart`
- Create: `lib/features/insights/presentation/map/layers/clustered_marks_layer.dart`
- Create: `lib/features/insights/presentation/map/layers/map_legend_block.dart`
- Create: `lib/features/insights/presentation/map/map_record_card.dart`
- Test: `test/features/insights/presentation/map/map_mark_test.dart`, `clustered_marks_layer_test.dart`, `map_legend_block_test.dart`

**Interfaces (produces):**

```dart
enum MapMarkShape { diamond, square, ring, triangleDown, triangleUp, glyph }

/// A layer's point mark: shape, fixed hue, white outline, optional count or
/// icon, a selected ring, a button for semantics. [extent] is the tap
/// target's side, never under kMinInteractiveDimension.
class MapMark extends StatelessWidget {
  const MapMark({super.key, required this.shape, required this.color,
    required this.semanticsLabel, this.size = 22, this.label, this.icon,
    this.selected = false, this.onTap});
  static double extentFor(double size);
}

/// A text label on the map (a record flag, a trip name), one line, ellipsis.
class MapLabelMark extends StatelessWidget {
  const MapLabelMark({super.key, required this.text, required this.color,
    required this.semanticsLabel, this.selected = false, this.onTap});
  static const Size extent; // fixed marker box the label is laid out in
}

/// Where a layer's marks sit around a shared position.
abstract final class MapMarkSlot {
  static const records = Alignment.topRight;
  static const photos = Alignment.topLeft;
  static const sightings = Alignment.bottomRight;
  static const planned = Alignment.bottomLeft;
  static const trips = Alignment.bottomCenter;
  static const own = Alignment.center;
}

class MapMarkSpec {
  const MapMarkSpec({required this.key, required this.point,
    required this.size, required this.child});
  final String key; final LatLng point; final Size size; final Widget child;
}

/// One layer's marks, merged when close, wrapped at the date line.
class ClusteredMarksLayer extends StatefulWidget {
  const ClusteredMarksLayer({super.key, required this.marks,
    required this.identity, required this.clusterBuilder,
    this.alignment = MapMarkSlot.own, this.clusterSize, this.clusterRadius = 36});
  /// The marker list is rebuilt only when this changes (`identical`).
  final Object identity;
  final List<MapMarkSpec> marks;
  final Alignment alignment;
  final Widget Function(BuildContext context, List<String> keys) clusterBuilder;
}

class MapLegendBlock extends StatelessWidget {
  const MapLegendBlock({super.key, required this.title,
    this.rows = const [], this.notes = const []});
  final String title;
  final List<(Widget swatch, String text)> rows;
  final List<String> notes;
  /// A block that reports a layer's state from its provider: the block
  /// [data] builds, "None in this view" when [isEmpty], the load-failed
  /// line with a retry on error, and nothing but the title while loading.
  static Widget async<T>({required String title, required AsyncValue<T> value,
    required bool Function(T) isEmpty, required MapLegendBlock Function(T) data,
    required VoidCallback onRetry});
}

/// A tapped record's card: the site card's frame for every other layer.
class MapRecordCard extends StatelessWidget {
  const MapRecordCard({super.key, required this.title, this.facts = const [],
    this.body, this.actions = const []});
  final String title; final List<String> facts;
  final Widget? body; final List<Widget> actions;
}
```

`ClusteredMarksLayer` carries what `_SitesMapLayerState` does today: the cached marker list, spread-in-place only from `kInsightsClusterMaxZoom`, `zoomToBoundsOnClick: false`, `onClusterTap` through `InsightsMapFrame.maybeOf(context)?.zoomToBounds`, `WorldWrappedMarkerClusterLayer`. The alignment is applied to each `Marker` and to the cluster. The Sites layer is not moved onto it.

- [ ] **Step 1: Write the failing tests.**
  - `map_mark_test.dart`: `extent is never under the minimum tap target` (`MapMark.extentFor(8) >= kMinInteractiveDimension`); `a mark is a button with its label` (semantics); `tap calls onTap`; `a count is drawn when given`; `a long label is cut to one line` (`MapLabelMark` with an 80-character text reports no overflow).
  - `clustered_marks_layer_test.dart` (inside a `FlutterMap` with `serveFakeHost`): `two far marks draw two marks`; `two marks at one point merge and call clusterBuilder with both keys`; `the same identity keeps the marker list` (pump twice with a new list but the same identity; the first list's child is still shown); `a new identity rebuilds`.
  - `map_legend_block_test.dart`: `shows title, rows and notes`; `async shows None in this view when empty`; `async shows the failure and retries`; `async shows only the title while loading`.
- [ ] **Step 2:** Run. Expected: compile failures.
- [ ] **Step 3:** Implement the four files. Shapes are drawn with `ShapeDecoration` or a small `CustomPainter`; the outline is `MapDataColors.outline`.
- [ ] **Step 4:** Run the three files. Expected: pass.
- [ ] **Step 5:** Commit.

---

### Task 4: Entry and exit points

**Files:**
- Create: `lib/features/insights/domain/map/map_dive_records.dart`
- Create: `lib/features/insights/data/repositories/insights_repository_map_records.dart` (add `part` line to `insights_repository.dart`)
- Create: `lib/features/insights/presentation/providers/insights_map_record_providers.dart`
- Create: `lib/features/insights/presentation/map/layers/entry_exit_layer.dart`
- Modify: `insights_map_catalogue.dart`
- Modify: `test/features/insights/data/repositories/map_test_seed.dart` (optional entry and exit fix parameters on `dive`, plus `isPlanned`, `isDraft`, `excluded`, `outingId`, `altitude`, `tripId` where missing)
- Test: `test/features/insights/domain/map/map_dive_records_test.dart`, `test/features/insights/data/repositories/insights_repository_map_records_test.dart`, `test/features/insights/presentation/map/entry_exit_layer_test.dart`

**Interfaces (produces):**

```dart
class MapDiveFix {
  const MapDiveFix({required this.diveId, this.diveNumber, required this.date,
    this.siteName, this.entry, this.exit}); // at least one of entry, exit
  LatLng get anchor => entry ?? exit!;
  double? get driftMeters;   // null without both
  int? get driftBearing;     // whole degrees true, 0 to 359, entry to exit
}
class MapDiveFixes { const MapDiveFixes(this.fixes, this.divesInScope); }

// InsightsRepositoryMapRecords
Future<MapDiveFixes> getMapDiveFixes({String? diverId, DiveFilterState filter});

final mapDiveFixesProvider = FutureProvider<MapDiveFixes>(...);
const String kEntryExitLayerId = 'entryExit';
const double kDriftMinZoom = 13;
class EntryExitLayer extends InsightsMapLayer { ... } // yourDives, off, drawOrder 38
```

Layer: entry triangles (and the up triangle of a dive with only an exit) go through `ClusteredMarksLayer`, key = dive id, `MapMarkSlot.own`. From `kDriftMinZoom`, an unclustered `MarkerLayer` of exit triangles and a dotted `PolylineLayer` in `MapTrackColors.driftLine` for dives with both. Card: title is the dive's number and date as the dive list shows them, facts are the site name and `card_drift` when both fixes exist; action Open dive pushes `/dives/<id>`. Legend rows: entry, exit, drift; note `legend_fixCount`. Frame points: anchors.

- [ ] **Step 1: Write the failing tests.**
  - Domain: `drift is the distance and bearing from entry to exit` (entry 12.0, -68.0 and exit 12.0, -67.99: about 1088 m, bearing 90); `drift is null without both fixes`; `anchor is the exit when there is no entry`.
  - Repository: `a dive with an entry fix is returned with its site name`; `a dive with only an exit fix is returned`; `a 0, 0 fix and an out-of-range fix are dropped` (and a dive left with neither is not returned); `divesInScope counts every in-scope dive`; `another diver's, a planned and an excluded dive are left out`; `the filter narrows the fixes` (a date range).
  - Widget: `the layer draws a down triangle per entry`; `exits and drift lines appear only from the drift zoom`; `tapping a triangle opens the dive's card with its drift`; `the legend says how many dives have a fix`.
- [ ] **Step 2:** Run. Expected: compile failures.
- [ ] **Step 3:** Implement. Plausibility is applied in Dart after the read.
- [ ] **Step 4:** Run the three files. Expected: pass.
- [ ] **Step 5:** Commit.

---

### Task 5: Records and extremes

**Files:**
- Modify: `map_dive_records.dart`, `insights_repository_map_records.dart`, `insights_map_record_providers.dart`, `insights_map_catalogue.dart`
- Create: `lib/features/insights/presentation/map/layers/records_layer.dart`
- Test: the Task 4 domain and repository test files, `test/features/insights/presentation/map/records_layer_test.dart`

**Interfaces (produces):**

```dart
enum MapRecordKind { deepest, longest, coldest, warmest, shallowest, first,
  last, northernmost, southernmost, highestAltitude }
class MapRecordEntry { const MapRecordEntry({required this.kind,
  required this.diveId, this.diveNumber, required this.date,
  required this.siteName, this.position, this.value}); }
  // value: metres, seconds, degrees C or metres of altitude; null for
  // first, last, northernmost, southernmost
class MapRecordFlag { final LatLng position; final List<MapRecordEntry> entries;
  String get key; } // key from the position, stable across rebuilds
({List<MapRecordFlag> flags, List<MapRecordKind> offMap})
    groupRecordFlags(List<MapRecordEntry> entries);

class MapDivePlace { final String siteName; final LatLng position; }
Future<Map<String, MapDivePlace>> getMapDivePlaces(List<String> diveIds);
Future<List<MapRecordEntry>> getMapExtremes({String? diverId, DiveFilterState filter});

final mapRecordEntriesProvider = FutureProvider<List<MapRecordEntry>>(...);
const String kRecordsLayerId = 'records';
class RecordsLayer extends InsightsMapLayer { ... } // yourDives, off, drawOrder 40
```

`mapRecordEntriesProvider` awaits `filteredDiveRecordsProvider.future`, maps its seven records to entries, places them with `getMapDivePlaces`, and appends `getMapExtremes`. Extremes: northernmost and southernmost are the dive at the greatest and least site latitude among in-scope dives with a drawable site (ties: the earliest dive); highest altitude is the greatest `COALESCE(d.altitude, s.altitude)` above zero. Flags use `MapLabelMark` at `MapMarkSlot.records`; the label is `record_flag(short name, value)` for the first entry in `MapRecordKind` order, plus `record_more` when the flag holds more. The cluster label is `cluster_records`. Card: one row per entry (the record's full title, its value in the diver's units, dive number and date); a row pushes `/dives/<id>`. Legend note `legend_recordsOffMap` with the short names joined by ", ".

- [ ] **Step 1: Write the failing tests.**
  - Domain: `records at one position share a flag, in kind order`; `a record with no position is listed off the map`; `no entries give no flags`.
  - Repository: `getMapDivePlaces returns only dives whose site is drawable`; `extremes pick the northernmost and southernmost sites' dives`; `a tie takes the earliest dive`; `highest altitude prefers the dive's own altitude and ignores zero`; `extremes follow the filter and the diver`.
  - Widget: `a flag is labelled with the record and its value in the diver's units` (metric and imperial); `two records at one site read as one flag with +1`; `tapping a flag lists its records and a row opens the dive`; `the legend names records that are not on the map`; `an empty log shows None in this view`.
- [ ] **Step 2:** Run. Expected: compile failures.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the changed test files. Expected: pass.
- [ ] **Step 5:** Commit.

---

### Task 6: Planned dives

**Files:**
- Modify: `map_dive_records.dart`, `insights_repository_map_records.dart`, `insights_map_record_providers.dart`, `insights_map_catalogue.dart`
- Create: `lib/features/insights/presentation/map/layers/planned_layer.dart`
- Test: the Task 4 repository test file, `test/features/insights/presentation/map/planned_layer_test.dart`

**Interfaces (produces):**

```dart
class MapPlannedSite { const MapPlannedSite({required this.siteId,
  required this.name, required this.position, required this.count, this.next}); }
class MapPlannedSites { const MapPlannedSites(this.sites, this.unplaced); }
Future<MapPlannedSites> getMapPlannedSites({String? diverId, DiveFilterState filter});
Future<List<String>> getMapPlannedDiveIds({required String siteId,
  String? diverId, DiveFilterState filter});

final mapPlannedSitesProvider = FutureProvider<MapPlannedSites>(...);
const String kPlannedLayerId = 'planned';
class PlannedLayer extends InsightsMapLayer { ... } // yourDives, off, drawOrder 32
```

Marks: `MapMarkShape.ring` at `MapMarkSlot.planned`, key = site id, the count as its label when above one. Card: site name, `card_planned`, `card_nextPlanned`; actions View dives (`openChartDives` with `getMapPlannedDiveIds`) and Open site.

- [ ] **Step 1: Write the failing tests.**
  - Repository: `a planned dive at a drawable site is counted there with its date`; `a draft is left out`; `a planned dive on an outing with a logged dive is left out` (the mirrored case); `a planned dive with no site or an undrawable one counts as unplaced`; `a date range in the past hides planned dives`; `a filter the dive passes keeps it`; `another diver's plan is left out`; `getMapPlannedDiveIds returns exactly the counted dives`.
  - Widget: `a ring is drawn per site, with a count above one`; `the card offers View dives and Open site`; `the legend counts unplaced planned dives only above zero`.
- [ ] **Step 2:** Run. Expected: compile failures.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the changed test files. Expected: pass.
- [ ] **Step 5:** Commit.

---

### Task 7: GPS tracks

**Files:**
- Create: `lib/features/insights/domain/map/map_route_records.dart`
- Create: `lib/features/insights/data/repositories/insights_repository_map_routes.dart` (add `part` line)
- Modify: `insights_map_record_providers.dart`, `insights_map_catalogue.dart`
- Create: `lib/features/insights/presentation/map/layers/gps_tracks_layer.dart`
- Test: `test/features/insights/data/repositories/insights_repository_map_routes_test.dart`, `test/features/insights/presentation/map/gps_tracks_layer_test.dart`

**Interfaces (produces):**

```dart
const int kMapTrackLimit = 100;
class MapTrackRef { const MapTrackRef({required this.id, this.name,
  required this.start, required this.end}); } // trim-aware, wall clock as UTC
class MapTracks { const MapTracks(this.tracks, this.total); } // tracks capped, newest first
Future<MapTracks> getMapTracks({String? diverId, DiveFilterState filter,
  int limit = kMapTrackLimit});
/// Ticks on the tables step 3 reads that watchInsightsChanges does not:
/// gps_tracks, nav_tracks, trip_itinerary_days, liveaboard_detail_records.
/// Debounced like watchSiteMapMeasureChanges. (Media has its own stream.)
Stream<void> watchMapRecordChanges();

final mapTracksProvider = FutureProvider<MapTracks>(...);
const String kGpsTracksLayerId = 'gpsTracks';
class GpsTracksLayer extends InsightsMapLayer { ... } // routesAndTrips, off, drawOrder 24
```

Query: finished tracks (`COALESCE(trim_end_time, end_time) IS NOT NULL`); with an active filter, only those where an in-scope dive has `diveStartMillisSql('d')` between `COALESCE(trim_start_time, start_time) - 1800000` and `COALESCE(trim_end_time, end_time) + 1800000` (the tolerance read from `GpsTrackMatcher.toleranceSeconds`). `name` is the track's name, else its device name. Geometry per track: `gpsTrackGeometryProvider((id, TrackLod.thumbnail))`. Lines: `MapTrackStyle.underlay` plus `MapTrackStyle.line` in `MapDataColors.gpsTrack`. Glyph: `MapMarkShape.glyph` with a boat icon at the first point, through `ClusteredMarksLayer`, key = track id. Card: name (else the date), date, duration; action Open track pushes `$kTracksLocation/gps/<id>`. Legend rows: line, `legend_trackStart`; note `legend_capped` when `total > tracks.length`.

- [ ] **Step 1: Write the failing tests.**
  - Repository: `with no filter every finished track is returned, newest first`; `a track still recording is left out`; `with a filter, a track is kept when an in-scope dive starts inside its window`; `a dive 30 minutes before the start matches and 31 does not` (and the same after the end); `a trimmed track matches on its trimmed window`; `a track matching only another diver's dive is left out under a filter`; `the cap keeps the newest and reports the total`.
  - Widget (geometry provider overridden): `a track draws a line and a glyph at its start`; `a track with no geometry is skipped`; `tapping the glyph opens the track's card`; `the legend says when the cap dropped tracks`.
- [ ] **Step 2:** Run. Expected: compile failures.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the two files. Expected: pass.
- [ ] **Step 5:** Commit.

---

### Task 8: Underwater routes and coverage

**Files:**
- Modify: `map_route_records.dart`, `insights_repository_map_routes.dart`, `insights_map_record_providers.dart`, `insights_map_catalogue.dart`
- Create: `lib/features/insights/presentation/map/layers/underwater_routes_layer.dart`, `coverage_layer.dart`
- Test: the Task 7 repository test file, `test/features/insights/presentation/map/underwater_routes_layer_test.dart`

**Interfaces (produces):**

```dart
const int kMapRouteLimit = 100;
const double kCoverageWidthMeters = 10; // 5 m either side
class MapRouteRef { const MapRouteRef({required this.id, this.name,
  required this.start, this.distanceMeters, this.maxDepthMeters,
  required this.anchor}); }
class MapRoutes { const MapRoutes(this.routes, this.total, this.unanchored); }
  // routes: anchored only, capped, newest first; total: anchored in scope
Future<MapRoutes> getMapRoutes({String? diverId, DiveFilterState filter,
  int limit = kMapRouteLimit});

final mapRoutesProvider = FutureProvider<MapRoutes>(...);
/// The drawn line of each route in [mapRoutesProvider] that has loaded,
/// by route id; a route whose samples give no line maps to an empty list.
final mapRouteLinesProvider = Provider<Map<String, List<LatLng>>>(...);
const String kRoutesLayerId = 'routes';
const String kCoverageLayerId = 'coverage';
class UnderwaterRoutesLayer extends InsightsMapLayer { ... } // routesAndTrips, off, drawOrder 26
class CoverageLayer extends InsightsMapLayer { ... }         // routesAndTrips, off, drawOrder 15
```

Query: `nav_tracks n` with `(n.diver_id = ? OR n.diver_id IS NULL)` when a diver is given; with an active filter, only routes whose `dive_id` is an in-scope dive. Anchored means both anchor columns drawable. `mapRouteLinesProvider` watches `navTrackByIdProvider(id)` per route and reads `navTrackDrawnPoints(route)`. Routes layer: line in `MapDataColors.underwaterRoute` with the `MapTrackStyle` underlay; glyph (a route icon) at the anchor, clustered, key = route id. Card: name (else source file name, else date), date, `card_distance`, `card_deepest`; action Open route pushes `$kTracksLocation/underwater/<id>`. Coverage: one `PolylineLayer` per route so tints from different dives add and a route crossing itself does not; `strokeWidth: kCoverageWidthMeters`, `useStrokeWidthInMeter: true`, `MapDataColors.coverage` at a fixed alpha, no border. Coverage legend rows: a light and a strong swatch (`legend_coverageOnce`, `legend_coverageMore`); notes `legend_coverageWidth` with half the width through `formatDistance`, `legend_coverageZoom`, and `legend_noAnchor` above zero. Coverage has no card and no frame points.

- [ ] **Step 1: Write the failing tests.**
  - Repository: `an anchored route linked to an in-scope dive is returned`; `a route with no anchor is counted, not returned`; `an unlinked route shows with no filter and not with one`; `another diver's route is left out and an ownerless one is kept`; `the cap keeps the newest anchored routes`.
  - Widget (route provider overridden): `a route draws its line and a glyph at its anchor`; `an anchored route with no drawable samples keeps its glyph`; `coverage draws one metre-width band per route`; `both layers on read the routes once` (a counting override); `the legends count routes with no anchor`; `tapping the glyph opens the route's card in the diver's units`.
- [ ] **Step 2:** Run. Expected: compile failures.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the two files. Expected: pass.
- [ ] **Step 5:** Commit.

---

### Task 9: Trips

**Files:**
- Modify: `map_route_records.dart`, `insights_repository_map_routes.dart`, `insights_repository_chart_dives.dart` (one loader), `insights_map_record_providers.dart`, `insights_map_catalogue.dart`
- Create: `lib/features/insights/presentation/map/layers/trips_layer.dart`
- Test: the Task 7 repository test file, `test/features/insights/domain/map/map_route_records_test.dart`, `test/features/insights/presentation/map/trips_layer_test.dart`

**Interfaces (produces):**

```dart
class MapTrip { const MapTrip({required this.id, required this.name,
  this.start, this.end, required this.isLiveaboard, this.vesselName,
  required this.divesInScope, required this.sitePoints,
  required this.routeStops});
  /// Middle of its dive sites, else of its route stops; null with neither.
  LatLng? get labelPoint; }
class MapTrips { const MapTrips(this.trips, this.unplaced); } // trips: placed only
Future<MapTrips> getMapTrips({String? diverId, DiveFilterState filter});
Future<List<String>> getMapTripDiveIds({required String tripId,
  String? diverId, DiveFilterState filter});

final mapTripsProvider = FutureProvider<MapTrips>(...);
const String kTripsLayerId = 'trips';
class TripsLayer extends InsightsMapLayer { ... } // routesAndTrips, off, drawOrder 22
```

Read: trips the diver can see (`VisibilityFilter.sqlFragment(kind: SharedItemKind.trip)`, as `TripMapPointQueries` does), joined to their in-scope dives through `tripDivesJoinSql` (side trips counted) for `divesInScope` and distinct drawable site positions. Route stops: embark position, then `trip_itinerary_days` with drawable positions in `day_number` order (through `tripHomesJoinSql`, only for a trip with a start date, as the trip maps require), then the disembark position. With an active filter a trip with `divesInScope == 0` is dropped. A kept trip with no `labelPoint` counts as unplaced. `labelPoint` uses the spherical mean `trip_map_geometry.dart` already implements. Marks: `MapLabelMark` at `MapMarkSlot.trips`, key = trip id; cluster label `cluster_trips`. Route: a dashed polyline in `MapDataColors.trips` for a trip with two or more route stops, given raw positions as journey lines are. Card: name, the date range as the Trips list shows it, the trip type (and vessel for a liveaboard), `insights_map_card_dives(divesInScope)`; actions View dives (hidden when `divesInScope == 0`) and Open trip (`/trips/<id>`). Legend rows: `legend_tripName`, `legend_tripRoute`; note `legend_tripsOffMap` above zero.

Update the spec's Trips legend line to include the unplaced note.

- [ ] **Step 1: Write the failing tests.**
  - Domain: `the label sits at the middle of the dive sites`; `with no dive sites it uses the route stops`; `with neither it has no label point`.
  - Repository: `a trip with in-scope dives carries their site positions once each`; `a side trip's dives count for its larger trip`; `with a filter, a trip with no in-scope dive is dropped`; `with no filter, a trip with only planned dives is kept`; `route stops run embark, days in order, disembark`; `a day without a position is skipped`; `a trip with no dates has no itinerary stops`; `a trip the diver cannot see is left out`; `a trip with no position anywhere counts as unplaced`; `getMapTripDiveIds returns the counted dives`.
  - Widget: `a trip's name is drawn below its position`; `a trip with two stops draws a dashed line and one with a single stop does not`; `the card shows dates and vessel and opens the trip`; `View dives is hidden for a trip with no dives in scope`.
- [ ] **Step 2:** Run. Expected: compile failures.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the three files. Expected: pass.
- [ ] **Step 5:** Commit.

---

### Task 10: Species sightings

**Files:**
- Create: `lib/features/insights/domain/map/map_life_records.dart`
- Create: `lib/features/insights/data/repositories/insights_repository_map_life.dart` (add `part` line)
- Create: `lib/features/insights/presentation/providers/insights_map_life_providers.dart`
- Create: `lib/features/insights/presentation/map/layers/sightings_layer.dart`
- Modify: `insights_map_catalogue.dart`, `map_test_seed.dart` (a `sighting` and a `species` helper)
- Test: `test/features/insights/domain/map/map_life_records_test.dart`, `test/features/insights/data/repositories/insights_repository_map_life_test.dart`, `test/features/insights/presentation/map/sightings_layer_test.dart`

**Interfaces (produces):**

```dart
const int kMapTopSpecies = 5;
class MapSpeciesCount { final String speciesId; final String name; final int sightings; }
class MapSightingSite { const MapSightingSite({required this.siteId,
  required this.name, required this.position, required this.sightings,
  required this.dives, required this.top, required this.speciesCount}); }
class MapSightings { const MapSightings(this.sites, this.unplaced); }
/// Mark size for [sightings] when the largest site has [max]: area follows
/// the count, between kSightingMinSize and kSightingMaxSize.
double sightingMarkSize(int sightings, int max);

Future<MapSightings> getMapSightings({String? diverId, DiveFilterState filter,
  String? speciesId});
Future<List<MapSpeciesCount>> getMapSightedSpecies({String? diverId,
  DiveFilterState filter}); // most sighted first, then name
Future<List<String>> getMapSightingDiveIds({required String siteId,
  String? speciesId, String? diverId, DiveFilterState filter});

final mapSightingsSpeciesChoiceProvider = StateProvider<String?>((ref) => null);
final mapSightedSpeciesProvider = FutureProvider<List<MapSpeciesCount>>(...);
/// The choice while it is still sighted in scope, else null (all species).
final mapSightingsSpeciesProvider = FutureProvider<String?>(...);
final mapSightingsProvider = FutureProvider<MapSightings>(...);
const String kSightingsLayerId = 'sightings';
class SightingsLayer extends InsightsMapLayer { ... } // lifeAndPhotos, off, drawOrder 34
```

A sighting is a distinct `(dive_id, species_id)` pair. `sightings` and `top` count pairs; `dives` counts distinct dives; `speciesCount` distinct species. Species names are shown as `insights_marine_life_page.dart` shows them. Marks: `MapMarkShape.diamond` at `MapMarkSlot.sightings`, sized by `sightingMarkSize`, key = site id; a merged mark adds its members' sightings. Options: one row, `sightings_species`, opening the searchable picker step 2 uses for its gear item, with `sightings_all` first. Card: site name, `card_sightings`; with all species the top five as "name, count" lines and `card_moreSpecies` when `speciesCount > 5`; with one species `card_seenOnDives`. Actions View dives (`getMapSightingDiveIds`) and Open site. Legend: three reference diamonds, the picked species' name when one is picked, `legend_sightingsOffMap` above zero.

- [ ] **Step 1: Write the failing tests.**
  - Domain: `size follows the square root of the count between the limits`; `one site, or every site equal, takes the middle size`.
  - Repository: `a species logged twice on one dive is one sighting`; `the count column does not multiply sightings`; `top species are ordered by sightings then name, five at most`; `a picked species narrows sites, counts and dives`; `sightings on a dive with no drawable site count as unplaced`; `planned, excluded and another diver's dives add nothing`; `the filter narrows it`; `getMapSightedSpecies lists only species sighted in scope`; `getMapSightingDiveIds returns the counted dives`.
  - Widget: `a diamond per site, larger where more was sighted`; `picking a species redraws for it and the legend names it`; `a picked species that leaves scope falls back to all`; `the card lists the top five and counts the rest`; `the legend counts unplaced sightings only above zero`.
- [ ] **Step 2:** Run. Expected: compile failures.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the three files. Expected: pass.
- [ ] **Step 5:** Commit.

---

### Task 11: Photos and photo density

**Files:**
- Create: `lib/features/media/domain/entities/media_map_placement.dart`
- Create: `lib/features/media/data/repositories/media_library_map_placements.dart` (`part of` `media_library_repository.dart`; add the `part` line)
- Modify: `map_life_records.dart`, `insights_repository_map_life.dart`, `insights_map_life_providers.dart`, `insights_map_catalogue.dart`
- Create: `lib/features/insights/presentation/map/layers/photos_layer.dart`, `photo_density_layer.dart`
- Test: `test/features/media/data/repositories/media_library_map_placements_test.dart`, the Task 10 domain and repository test files, `test/features/insights/presentation/map/photos_layer_test.dart`

**Interfaces (produces):**

```dart
// media feature
class MediaMapPlacement { const MediaMapPlacement({required this.id,
  this.takenAt, required this.point, required this.diveIds}); }
class MediaMapPlacements {
  final List<MediaMapPlacement> placed;
  /// The dives of each mappable row that has no position, one set per row.
  final List<Set<String>> unplaced;
}
extension MediaLibraryMapPlacements on MediaLibraryRepository {
  /// What getMapPoints places, as positions only: the same rows (library
  /// scope for [diverId], photos and videos), the same resolveMediaPlacement.
  Future<MediaMapPlacements> getMapPlacements({required String? diverId});
}

// insights
const int kMapPhotoSamples = 12;
class MapPhotoSpot { const MapPhotoSpot({required this.position,
  required this.count, this.first, this.last, required this.diveIds,
  required this.sampleIds}); String get key; }
class MapPhotos { const MapPhotos(this.spots, this.unplaced); }
/// Keeps the placements the filter rule keeps ([inScope] null means no
/// filter), then groups them by position rounded to five decimals.
MapPhotos buildMapPhotos(MediaMapPlacements placements, Set<String>? inScope,
  {int samples = kMapPhotoSamples});

/// The in-scope dive ids, or null when the filter keeps every dive.
Future<Set<String>?> getInScopeDiveIds({String? diverId, DiveFilterState filter});
/// [ids] narrowed to in-scope dives, newest first.
Future<List<String>> getInScopeDiveIdsAmong(List<String> ids,
  {String? diverId, DiveFilterState filter});

final mapPhotosProvider = FutureProvider<MapPhotos>(...);
/// The media items of the selected spot's samples, for its thumbnails.
final mapPhotoSpotItemsProvider = FutureProvider.autoDispose
    .family<List<MediaItem>, String>(...); // by spot key
const String kPhotosLayerId = 'photos';
const String kPhotoDensityLayerId = 'photoDensity';
class PhotosLayer extends InsightsMapLayer { ... }       // lifeAndPhotos, off, drawOrder 36
class PhotoDensityLayer extends InsightsMapLayer { ... } // lifeAndPhotos, off, drawOrder 12
```

`getMapPlacements` reuses `_baseWhere(diverId, MediaLibraryFilter.none) & _mappable` and the same three joins as `getMapPoints`, selecting only the id, the taken date and the eight coordinates, and reads every dive link of those rows in one query on `media_owner_links`. A spot's `diveIds` are its items' dives narrowed to `inScope` when that is not null; `sampleIds` are the newest first. `mapPhotosProvider` also ticks on `MediaLibraryRepository.watchMapChanges()`. Marks: `MapMarkShape.square` with the count at `MapMarkSlot.photos`, key = spot key; merged marks add counts. Card: `card_photos`, the date range, a horizontal strip of the sample thumbnails drawn with the widget `MediaPlaceStrip` uses for its tiles, a tap opening `openLibraryMediaViewer(context, items, id)`; action View dives through `getInScopeDiveIdsAmong(spot.diveIds)`, hidden when the spot has no dives. Legend row `legend_photoSpot`; note `legend_photosOffMap` above zero. Photo density: `HeatMapLayer` over the spots weighted by count; legend strip titled with the layer, ends `legend_photoDensityLow` and `legend_photoDensityHigh`, drawn as the Dive density legend draws its strip; no card, no frame points.

- [ ] **Step 1: Write the failing tests.**
  - Media repository: `own GPS wins, then the dive's entry fix, then its site, then an attached site` (four rows, one per source); `an implausible own fix falls through to the dive's site`; `a row with no position is returned as unplaced with its dives`; `a document is not a map row`; `a photo on two dives carries both`; `another diver's dive photo is left out`; `the result matches getMapPoints for the same rows` (same ids, same points).
  - Domain: `with no filter every placement is kept`; `with a filter, a placement is kept when any of its dives is in scope`; `a photo with no dive is dropped under a filter`; `placements at one position form one spot with its date range`; `samples are the newest, capped`; `unplaced counts only rows the filter rule keeps`.
  - Repository: `getInScopeDiveIds is null with no filter and the kept ids with one`; `getInScopeDiveIdsAmong drops excluded and filtered-out dives`.
  - Widget: `a square shows the spot's count`; `two near spots merge and add`; `the card shows thumbnails and a tap opens the viewer` (opener injected); `View dives is hidden for a site-only photo spot`; `photo density draws a heat map from the same read` (a counting override proves one read with both layers on); `the legend counts photos with no position only above zero`.
- [ ] **Step 2:** Run. Expected: compile failures.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run the changed test files. Expected: pass.
- [ ] **Step 5:** Commit.

---

### Task 12: The page with every layer

**Files:**
- Test: `test/features/insights/presentation/pages/insights_map_page_layers_test.dart` (new), `insights_map_catalogue_test.dart`
- Modify: any file a failing test here points at

- [ ] **Step 1: Write the tests** (all record providers overridden with small fixtures):
  - `the panel lists three sections with their layers in the Goals order` (assert the thirteen switch keys `insights_map_layer_<id>` in order and the three headings).
  - `ids are unique, every layer is titled and grouped, draw orders are distinct and in the spec's order` (catalogue test).
  - `every layer adds its map layer and legend block when switched on and removes them when off` (loop the ten ids).
  - `a tap on a second layer's mark replaces the first layer's card`.
  - `switching a layer off closes its card and leaves another layer's card alone`.
  - `fit-all includes a non-site layer's points` (photos far from every site: after Fit all the camera's bounds contain them).
  - `the empty state stays hidden when a layer has points and no site does` (no sites, entry fixes present, Entry and exit points on).
  - `marks at one site do not cover each other's tap targets` (Sites, Planned, Sightings, Records and Photos on, all at one position: each of the five can be tapped and opens its own card).
  - `on a phone the panel scrolls to the last layer and the legend stays collapsed` (390x844).
  - `two thousand photo spots and two thousand entry fixes build without a timeout` (pump once; expect no exception and fewer drawn marks than records).
- [ ] **Step 2:** Run both files. Fix what fails in the owning layer or shared file.
- [ ] **Step 3:** Run every test file this plan created or changed, one path per argument. Expected: pass.
- [ ] **Step 4:** Commit.

---

### Task 13: Finish

- [ ] **Step 1:** `dart format .` then `flutter analyze` (whole repo). Expected: no issues. Check that no new file passes 800 lines and that `insights_map_page.dart` did not grow past it: `wc -l` on the files this plan touched.
- [ ] **Step 2:** Scan the added lines for non-ASCII characters and em-dashes (`git diff origin/main --unified=0`), ARB translations aside.
- [ ] **Step 3:** After screenshots: add fixtures for every layer to the throwaway golden test, run with `STAGE=after`, and save `01-map-after*.png` for the same four views, plus `02-map-all-layers-after.png` (desktop, every layer on), `03-map-photo-card-after.png`, `04-map-records-card-after.png` and `05-map-coverage-after.png` (zoomed to one site). Delete `test/_pr_shots/`.
- [ ] **Step 4:** `git status` shows only intended files; commit anything left (`chore` for formatting only).
