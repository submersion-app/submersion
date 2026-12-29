# Trips maps and planned trip timeline Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in this session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Give the Trips list a world map and a small map on each detailed card, and give a planned trip's Overview the started trip's day timeline, a map banner, a countdown pill and tinted summary icons.

**Architecture:** Every trip's map points come from one SQL read (dive sites, wished sites, itinerary stops) exposed through one auto-disposed provider keyed by trip id. Three map widgets (world map, card map, plan banner) and two full screen pages draw from it with the app's existing map stack. The planned Overview reuses `TripStoryView` with the prepare page plugged in as its whole-trip page.

**Tech Stack:** Flutter, Riverpod, Drift (custom SQL), flutter_map 8, latlong2.

**Spec:** `docs/design/specs/2026-12-18-trips-maps-design.md`

Issue: #5886. Release v1.8.9.

## Global Constraints

- No em-dashes or en-dashes as punctuation anywhere: code, comments, strings, commits.
- Colours from `Theme.of(context).colorScheme` roles, `FeatureAccentColors` via `resolveFeatureAccent`, or `MapTrackColors`; no colour literals in widgets (`docs/developer/ui-conventions.md`).
- Padding, gaps and radii from `Spacing.*` and `Radii.*`; an off-scale value is a named constant with a doc comment.
- Every new string goes into all 12 ARB files (`lib/l10n/arb/app_{ar,de,en,es,fr,he,hu,it,ja,nl,pt,zh}.arb`) with a real translation, then `flutter gen-l10n`.
- Files stay under 800 lines; `trip_list_content.dart` (already 1348) only gains calls, never new widget classes.
- No schema change, no sync change, no new dependency.
- Paths in tests built with `p.join`; any test that sets process-wide state puts it back.
- Run only the test files written or changed, by path. Never a folder or the suite.
- Every embedded map is locked (`LockedMapInteraction` + `LockedMapScrollPassthrough`); pan and zoom only on full screen pages.
- Status is never colour alone: upcoming pins carry a glyph, the selected pin is larger with a second border.

## Review Focus

1. A trip whose sites straddle the date line (Fiji and Samoa): its anchor must sit in the Pacific, not near Greenwich. Pinned in Task 1.
2. A diver with several hundred trips to one place: the shared badge's sheet must open, list lazily and reach the last trip by scrolling. Pinned in Task 5.
3. Another profile's dives, a hidden trip, a draft dive, and an undated trip's itinerary must not become points. Pinned in Task 2.
4. A card map with no tiles (offline): dots on the map background, no spinner and no error widget. Pinned in Task 6.
5. A planned trip on its first day: the page must switch to the started trip's page with the strip and the selected day kept. Pinned in Task 9.

---

## File structure

| File | Responsibility |
| --- | --- |
| `lib/features/trips/domain/entities/trip_map_point.dart` (create) | `TripMapPoint`, `TripMapPointKind` |
| `lib/features/trips/domain/services/trip_map_geometry.dart` (create) | `tripMapAnchor`, `tripRouteStops`, `tripMapPinPoints` (pure) |
| `lib/features/trips/data/side_trip_sql.dart` (modify) | export `tripHomesJoinSql` for the non-dive sources |
| `lib/features/trips/data/repositories/trip_map_point_queries.dart` (create) | the one read |
| `lib/features/trips/presentation/providers/trip_map_point_providers.dart` (create) | `tripMapPointQueriesProvider`, `tripMapPointsProvider` |
| `lib/features/trips/presentation/widgets/maps/trip_map_pins.dart` (create) | `TripMapDot`, `TripMapCountBadge` |
| `lib/features/trips/presentation/widgets/maps/trip_pin_group_sheet.dart` (create) | bottom sheet listing a badge's trips |
| `lib/features/trips/presentation/widgets/maps/trips_world_map.dart` (create) | world map (embedded and full screen) |
| `lib/features/trips/presentation/widgets/maps/trip_list_world_map_row.dart` (create) | the list's first row |
| `lib/features/trips/presentation/pages/trips_world_map_page.dart` (create) | full screen world map |
| `lib/features/trips/presentation/widgets/maps/trip_card_map.dart` (create) | the card's small map |
| `lib/features/trips/presentation/widgets/maps/trip_plan_map_banner.dart` (create) | banner and its invitation |
| `lib/features/trips/presentation/pages/trip_plan_map_page.dart` (create) | full screen banner map |
| `trip_list_content.dart`, `trip_prepare_overview.dart`, `trip_overview_tab.dart`, `trip_story_view.dart`, `trip_story_hero.dart`, `trip_overview_summary_card.dart` (modify) | wiring and colour |

---

### Task 1: Map point entity and geometry

**Files:**
- Create: `lib/features/trips/domain/entities/trip_map_point.dart`
- Create: `lib/features/trips/domain/services/trip_map_geometry.dart`
- Test: `test/features/trips/domain/services/trip_map_geometry_test.dart`

**Interfaces:**
- Produces:
  - `enum TripMapPointKind { diveSite, wishedSite, itineraryStop }`
  - `class TripMapPoint extends Equatable { const TripMapPoint({required String tripId, required double latitude, required double longitude, required TripMapPointKind kind, required String label, String? siteId, DateTime? date}); bool get isStop; }` (`date` is the itinerary day's date, set only for a stop)
  - `LatLng? tripMapAnchor(List<TripMapPoint> points)`
  - `List<TripMapPoint> tripRouteStops(List<TripMapPoint> points)`
  - `List<TripMapPoint> tripMapPinPoints(List<TripMapPoint> points)`

- [ ] **Step 1: Write the failing tests**

```dart
test('one point is its own anchor', () {
  expect(tripMapAnchor([_site('a', 12.1, -68.2)]), const LatLng(12.1, -68.2));
});
test('no points has no anchor', () => expect(tripMapAnchor(const []), isNull));
test('an anchor across the date line sits in the Pacific', () {
  final a = tripMapAnchor([_site('fiji', -17.7, 178.0), _site('samoa', -13.8, -172.0)])!;
  expect(a.longitude.abs(), greaterThan(170));
});
test('the route is the stops in date order, repeats of one port collapsed', () {
  final route = tripRouteStops([
    _stop('Misool', -1.95, 130.35, DateTime(2027, 3, 9)),
    _stop('Sorong', -0.88, 131.26, DateTime(2027, 3, 3)),
    _stop('Wayag', -0.17, 130.03, DateTime(2027, 3, 6)),
    _stop('Wayag', -0.17, 130.03, DateTime(2027, 3, 7)),
    _site('blue-magic', -0.5, 130.6),
  ]);
  expect(route.map((p) => p.label), ['Sorong', 'Wayag', 'Misool']);
});
test('pins keep one point per site and one per stop place', () {
  final pins = tripMapPinPoints([
    _site('a', 1, 1, kind: TripMapPointKind.wishedSite),
    _site('a', 1, 1),
    _stop('Sorong', -0.88, 131.26, DateTime(2027, 3, 3)),
    _stop('Sorong', -0.88, 131.26, DateTime(2027, 3, 14)),
  ]);
  expect(pins, hasLength(2));
  expect(pins.first.kind, TripMapPointKind.diveSite); // a dive outranks a wish
});
```

- [ ] **Step 2: Run** `flutter test test/features/trips/domain/services/trip_map_geometry_test.dart`. Expected: FAIL, the library does not exist.

- [ ] **Step 3: Implement.** The anchor is the mean of the points' unit vectors (lat/lon to x, y, z, average, back to lat/lon); with a zero-length mean vector fall back to the first point. Route: stops only, sorted by `date`, a stop dropped when its coordinates equal the previous kept stop's. Pins: sites deduplicated by `siteId` (kind order `diveSite` before `wishedSite`), stops deduplicated by coordinates, sites first then stops.

- [ ] **Step 4: Run** the test file. Expected: PASS.

- [ ] **Step 5: Commit** `feat(trips): map point entity and geometry` with explicit paths.

### Task 2: One read for every trip's points

**Files:**
- Modify: `lib/features/trips/data/side_trip_sql.dart`
- Create: `lib/features/trips/data/repositories/trip_map_point_queries.dart`
- Test: `test/features/trips/data/repositories/trip_map_point_queries_test.dart`

**Interfaces:**
- Consumes: `TripMapPoint`, `TripMapPointKind` (Task 1).
- Produces:
  - `String tripHomesJoinSql({required String tripAlias, required String homeAlias})`: `JOIN <the existing _tripDiveHomesSql> <homeAlias>_map ON <homeAlias>_map.owner_id = <tripAlias>.id JOIN trips <homeAlias> ON <homeAlias>.id = <homeAlias>_map.home_id`.
  - `class TripMapPointQueries { Future<Map<String, List<TripMapPoint>>> getTripMapPoints({String? diverId}); }`

- [ ] **Step 1: Write the failing tests** with the fixture style of `trip_country_queries_test.dart` (`setUpTestDatabase`, raw inserts; sites carry `latitude`/`longitude`; wishes go in `trip_site_wishes`, stops in `trip_itinerary_days` with `date` in epoch ms).

```dart
test('a trip gets its dives\' sites, planned dives included', ...);  // keys: kind diveSite, siteId
test('a wished site is a point', ...);                                 // kind wishedSite
test('an itinerary day with coordinates is a stop carrying its date', ...);
test('a larger trip counts its side trip\'s dives, wishes and stops', ...);
test('a side trip counts only its own', ...);
test('a draft dive is not a point', ...);                              // is_draft = 1
test('another diver\'s dive is not a point', ...);                     // diverId: 'd1', dive owned by d2
test('a site without coordinates is not a point', ...);
test('an undated trip\'s itinerary stops are not points', ...);
test('a trip hidden from the profile has no entry', ...);             // seed as trip_hidden_visibility_test does
test('a hidden side trip adds nothing to its larger trip', ...);
test('a trip with no points has no entry', ...);
```

Each asserts on `result['T']` as a list of `(kind, label)` records, or `result.containsKey('T')` is false.

- [ ] **Step 2: Run** the test file. Expected: FAIL, the class does not exist.

- [ ] **Step 3: Implement.** One `customSelect` of three `UNION ALL` branches selecting `trip_id, kind, site_id, label, lat, lon, day_date`:
  - dives: `FROM trips t ${tripDivesJoinSql(tripAlias: 't', diveAlias: 'd', joinKind: 'INNER', extraOn: ' AND d.is_draft = 0' + (diverId != null ? ' AND d.diver_id = ?' : ''))} JOIN dive_sites s ON s.id = d.site_id`;
  - wishes: `FROM trips t ${tripHomesJoinSql(tripAlias: 't', homeAlias: 'h')} JOIN trip_site_wishes w ON w.trip_id = h.id JOIN dive_sites s ON s.id = w.site_id`;
  - stops: `FROM trips t ${tripHomesJoinSql(...)} JOIN trip_itinerary_days i ON i.trip_id = h.id WHERE h.start_date IS NOT NULL`.
  Every branch requires both coordinates non-null and applies `VisibilityFilter.sqlFragment` (kind `SharedItemKind.trip`) to `t`, and the wish and stop branches to `h` as well. No `DiveStatsScope` (the Dives tab lists excluded dives). Group rows by trip in Dart. Log and rethrow on error, as `TripCountryQueries` does.

- [ ] **Step 4: Run** the test file. Expected: PASS.

- [ ] **Step 5: Commit** `feat(trips): read every trip's map points in one query`.

### Task 3: The points provider

**Files:**
- Create: `lib/features/trips/presentation/providers/trip_map_point_providers.dart`
- Test: `test/features/trips/presentation/providers/trip_map_point_providers_test.dart`

**Interfaces:**
- Consumes: `TripMapPointQueries` (Task 2).
- Produces:
  - `final tripMapPointQueriesProvider = Provider<TripMapPointQueries>(...)`
  - `final tripMapPointsProvider = FutureProvider.autoDispose<Map<String, List<TripMapPoint>>>(...)`: reads `validatedCurrentDiverIdProvider`, calls `invalidateOnTripListChanges(ref)`, and invalidates itself on `siteRepositoryProvider.watchSitesChanges()`, `tripSiteWishRepositoryProvider.watchChanges()` and `itineraryDayRepositoryProvider.watchItineraryChanges()`.

- [ ] **Step 1: Write the failing tests**: `'a new wish shows without a restart'` and `'a new itinerary stop shows without a restart'`: with the test database, read the provider, insert through the repository, wait for the tick, read again, expect the new point.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement** as `tripCountriesProvider` does.
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(trips): provide every trip's map points`.

### Task 4: Pins and strings

**Files:**
- Create: `lib/features/trips/presentation/widgets/maps/trip_map_pins.dart`
- Modify: the 12 ARB files, then `flutter gen-l10n`
- Test: `test/features/trips/presentation/widgets/maps/trip_map_pins_test.dart`

**Interfaces:**
- Produces:
  - `class TripMapDot extends StatelessWidget { const TripMapDot({required bool upcoming, IconData? glyph, bool emphasized = false, double size = 20}); }`: fill `primary` (ended) or `tertiary` (upcoming), border and glyph in the matching `on*` role; `emphasized` draws it 1.4x with a second `outline` ring.
  - `class TripMapCountBadge extends StatelessWidget { const TripMapCountBadge({required int count, required Widget child}); }`: the count on the child's corner in `secondaryContainer`, as the day map's group badge.
  - Strings (key: English):
    - `trips_worldMap_semantics`: `Map of your trips`
    - `trips_worldMap_title`: `Trips map`
    - `trips_worldMap_tripGroup`: `{count, plural, other{{count} trips here}}`
    - `trips_planMap_semantics`: `{count, plural, =1{Map of 1 place on this trip} other{Map of {count} places on this trip}}`
    - `trips_planMap_invite`: `The sites you want to dive will show on a map here.`
    - `trips_planMap_inviteAction`: `Add sites`
    - `trips_planMap_placeGroup`: `{count, plural, other{{count} places here}}`
    - The expand button reuses `trips_story_dayMap_expand`.

- [ ] **Step 1: Write the failing tests**: `'an upcoming dot carries its glyph'` (finds `Icons.sailing`), `'an emphasized dot is larger'` (compares `tester.getSize`), `'the badge shows its count'`.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement** the widgets; add the strings to every ARB file with translations and run `flutter gen-l10n`.
- [ ] **Step 4: Run** the pin test and `test/l10n/arb_parity_test.dart`, `test/l10n/untranslated_english_values_test.dart`, `test/l10n/plural_zero_count_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(trips): trip map pins and strings`.

### Task 5: World map and its full screen page

**Files:**
- Create: `lib/features/trips/presentation/widgets/maps/trips_world_map.dart`
- Create: `lib/features/trips/presentation/widgets/maps/trip_pin_group_sheet.dart`
- Create: `lib/features/trips/presentation/pages/trips_world_map_page.dart`
- Test: `test/features/trips/presentation/widgets/maps/trips_world_map_test.dart`

**Interfaces:**
- Consumes: Tasks 1, 3, 4.
- Produces:
  - `class TripsWorldMap extends ConsumerStatefulWidget { const TripsWorldMap({required List<Trip> trips, required Map<String, List<TripMapPoint>> points, required DateTime today, required ValueChanged<Trip> onTripTap, String? selectedTripId, VoidCallback? onExpand, bool interactive = false}); static const double maxFitZoom = 6; static const double groupRadius = 32; }`
  - `Future<void> showTripPinGroupSheet(BuildContext context, {required List<Trip> trips, required ValueChanged<Trip> onChoose})`
  - `void showTripsWorldMapPage(BuildContext context, {required List<Trip> trips, required Map<String, List<TripMapPoint>> points, required ValueChanged<Trip> onTripTap})`

- [ ] **Step 1: Write the failing tests** (`getBaseOverrides`, blank tiles via `serveFakeHost('tile.openstreetmap.org', FakeResponse.bytes(TileProvider.transparentImage, contentType: 'image/png'))` and `useFakePathProvider`, both put back):
  - `'one pin per trip with points, none for a trip without'`
  - `'an upcoming trip\'s pin is tertiary with its type glyph'`
  - `'the selected trip\'s pin is emphasized'`
  - `'tapping a pin reports its trip'`
  - `'trips at one place share a badge that opens a sheet of them, newest first'`
  - `'a badge of 300 trips opens a sheet that scrolls to the last'` (Review Focus 2: `scrollUntilVisible` to the oldest name)
  - `'each pin is a button named for its trip'` (semantics)
  - `'the embedded map is locked and has the expand button'` (finds `LockedMapScrollPassthrough` and `Key('trips-world-map-expand')`)
  - `'the full screen page pans and zooms and carries the layers control'` (finds `TrackpadZoomMap` and `MapCornerControls`; a pin tap pops the page and reports the trip)
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement.** Anchors via `tripMapAnchor`; camera `WorldCameraFit` over the anchors with `maxZoom: maxFitZoom`; pins grouped per frame with `groupNearbyPins` as `TripDayMap._markers` does; upcoming means `!trip.hasDates || !trip.endsBefore(today)`. Embedded: `LockedMapInteraction` + `LockedMapScrollPassthrough`, `MapOverlayScope.none`. Full screen: `TrackpadZoomMap`, `northUpMapInteraction()`, `MapOverlayScope.all`, `MapCornerControls`, routed as `showTripDayMapPage` is.
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(trips): world map of the trips`.

### Task 6: The card's small map

**Files:**
- Create: `lib/features/trips/presentation/widgets/maps/trip_card_map.dart`
- Modify: `lib/features/trips/presentation/widgets/trip_list_content.dart` (`TripListTile` leading only)
- Test: `test/features/trips/presentation/widgets/maps/trip_card_map_test.dart`, `test/features/trips/presentation/widgets/trip_list_tile_layout_test.dart`

**Interfaces:**
- Consumes: Tasks 1, 3, 4.
- Produces: `class TripCardMap extends StatelessWidget { const TripCardMap({required List<TripMapPoint> points, required bool upcoming}); static const double size = 48; static const double maxZoom = 10; }`

- [ ] **Step 1: Write the failing tests**:
  - `'a card map draws a dot per pin point and takes no taps or semantics'`
  - `'with no tiles it shows its dots and no spinner'` (Review Focus 4: tile host answers 404 after the map is built; expect no `CircularProgressIndicator`, no `ErrorWidget`, dots present)
  - In `trip_list_tile_layout_test.dart`: `'a detailed card with points leads with its map'`, `'a card with no points keeps its icon'`, `'a card with a cover keeps its cover and icon'`, `'in selection mode the leading slot is the checkbox'`.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement.** `RepaintBoundary` > `ClipRRect(Radii.r8)` > `IgnorePointer` > `ExcludeSemantics` > `FlutterMap` (`WorldCameraFit` over `tripMapPinPoints`, `maxZoom: maxZoom`, `InteractionOptions(flags: InteractiveFlag.none)`), `SubmersionMapLayers(overlays: MapOverlayScope.none, maxZoomOverride: maxZoom)`, `MarkerLayer` of 8 px `TripMapDot`s. In `TripListTile`, watch `tripMapPointsProvider.select((a) => a.value?[trip.id])` and pass `TripCardMap` as `SelectionLeading`'s child when points are non-empty and `cover == null`.
- [ ] **Step 4: Run** both files. Expected: PASS.
- [ ] **Step 5: Commit** `feat(trips): a small map on each trip card`.

### Task 7: The world map in the list

**Files:**
- Create: `lib/features/trips/presentation/widgets/maps/trip_list_world_map_row.dart`
- Modify: `lib/features/trips/presentation/widgets/trip_list_content.dart` (`_buildTripList`)
- Test: `test/features/trips/presentation/widgets/trip_list_world_map_test.dart`

**Interfaces:**
- Consumes: Task 5.
- Produces: `class TripListWorldMapRow extends ConsumerWidget { const TripListWorldMapRow({required List<TripWithStats> trips, required DateTime today, required ValueChanged<Trip> onTripTap, String? selectedTripId}); static const double phoneHeight = 180; static const double wideHeight = 220; }`; renders nothing when no listed trip has points.

- [ ] **Step 1: Write the failing tests** (harness of `trip_list_upcoming_test.dart`, plus `tripMapPointsProvider` overridden):
  - `'the list opens on the world map in detailed, compact and dense modes'`
  - `'table mode has no world map'`
  - `'no map when no listed trip has a point'`
  - `'the map shows only the listed trips'` (a filtered list of 2 of 3 trips gives 2 pins)
  - `'the map scrolls away with the list'` (drag the list; the map's top goes negative)
  - `'a pin tap opens the trip as its row does'` (router reaches `/trips/<id>`), and in selection mode it ticks the trip
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement.** Add a `_MapRow` sentinel as the first element of `rows` when the view mode is not table; its item builder returns `TripListWorldMapRow(trips: trips, today: today, onTripTap: _handleRowTap, selectedTripId: ...)` with `Spacing.s16` horizontal padding. `KeyboardListNavigator` keys are unchanged. Height `wideHeight` from 600 logical pixels of width.
- [ ] **Step 4: Run** the new file and `trip_list_upcoming_test.dart`, `trip_list_content_test.dart`, `trip_list_undated_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(trips): world map above the trip list`.

### Task 8: The plan map banner and its full screen page

**Files:**
- Create: `lib/features/trips/presentation/widgets/maps/trip_plan_map_banner.dart`
- Create: `lib/features/trips/presentation/pages/trip_plan_map_page.dart`
- Test: `test/features/trips/presentation/widgets/maps/trip_plan_map_banner_test.dart`

**Interfaces:**
- Consumes: Tasks 1, 3, 4.
- Produces:
  - `class TripPlanMapBanner extends ConsumerWidget { const TripPlanMapBanner({required Trip trip, VoidCallback? onAddSites}); static const double phoneHeight = 200; static const double wideHeight = 280; }`: points from `tripMapPointsProvider` for `trip.id`; with none, the invitation when `onAddSites` is non-null, else nothing.
  - `void showTripPlanMapPage(BuildContext context, {required Trip trip, required List<TripMapPoint> points})`

- [ ] **Step 1: Write the failing tests**:
  - `'sites are tertiary dots and stops are flags'`
  - `'two dated stops draw a dashed route in date order'` (finds a `Polyline` with a dashed `StrokePattern` and points in date order)
  - `'the whole banner is one button that opens the full screen map'` (one semantics button labelled by `trips_planMap_semantics`; a tap on a pin pushes `TripPlanMapPage`)
  - `'no points shows the invitation, whose button calls onAddSites'`
  - `'no points and no onAddSites shows nothing'`
  - `'the banner is never taller than a third of its space'` (300-tall box: banner height 100)
  - `'on the full screen map a pin tap shows its name, and a badge lists its places'`
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement.** Locked map as the day map's story card; `MapTrackStyle.line(points: route, strokeWidth: 2, pattern: const StrokePattern.dashed(segments: [8, 6]))` over `MapTrackStyle.underlay`; one `Semantics(button: true)` with `excludeSemantics: true` around an `InkWell`. Full screen page: interactive, `MapCornerControls`, a tapped pin shows its label in a `Material` chip above it; a badge opens a bottom sheet of names, choosing one selects that pin.
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(trips): map banner for a planned trip`.

### Task 9: The planned Overview gets the timeline, banner and colour

**Files:**
- Modify: `lib/features/trips/presentation/widgets/story/trip_story_view.dart`
- Modify: `lib/features/trips/presentation/widgets/trip_overview_tab.dart`
- Modify: `lib/features/trips/presentation/widgets/overview/trip_prepare_overview.dart`
- Modify: `lib/features/trips/presentation/widgets/story/trip_story_hero.dart`
- Modify: `lib/features/trips/presentation/widgets/overview/trip_overview_summary_card.dart`
- Test: `test/features/trips/presentation/widgets/trip_overview_tab_test.dart`, `test/features/trips/presentation/widgets/overview/trip_prepare_overview_test.dart`, `test/features/trips/presentation/widgets/story/trip_story_view_test.dart`, `test/features/trips/presentation/widgets/story/trip_story_hero_test.dart`, `test/features/trips/presentation/widgets/overview/trip_overview_summary_card_test.dart`

**Interfaces:**
- Consumes: Task 8.
- Produces:
  - `TripStoryView` gains `final WidgetBuilder? tripPageBuilder;`: when non-null it is built in place of `TripStoryTripPage`.
  - `TripPrepareOverview` gains `final bool showMap;` (default `true`) and puts `TripPlanMapBanner(trip: trip, onAddSites: tabRows ? () => open(TripDetailTab.dives) : null)` first, edge to edge.

- [ ] **Step 1: Write the failing tests**:
  - `'a dated planned trip shows the day strip over the planned trip page'` (finds `TripDayPicker` and `TripPrepareOverview`, not `TripStoryTripPage`)
  - `'tapping a day shows that day\'s page'` (finds `TripStoryDayPage`)
  - `'an undated trip shows the planned page with no strip'`
  - `'a planned trip opens on the Trip tile'`
  - `'on its first day the page becomes the story with the strip and day kept'` (Review Focus 5: pump with the clock the day before, select day 2, move the clock to day 1 and rebuild; `TripStoryTripPage` replaces the planned page only on the Trip tile, and the selection is still day 2)
  - `'the strip folds while an editor is open on the planned page'`
  - `'the banner is the first thing on the planned page'`
  - `'the countdown is a pill in the tertiary container'` (in `trip_story_hero_test.dart`: the `75 days until departure` text's `DecoratedBox` colour is `tertiaryContainer` and a calendar icon is present)
  - `'row icons take their feature accents'` (Checklist `planning`, Gear `equipment`, Itinerary `trips`, Plan `settings` with list accents on; all `primary` with them off)
  - `'the new trip page shows no banner and no invitation'`
- [ ] **Step 2: Run** the five files. Expected: the new tests FAIL.
- [ ] **Step 3: Implement.** In `TripOverviewTab`, a dated trip that `startsAfter(clock.now())` returns `TripStoryView(story: story, stats: tripWithStats, selection: selection, onEditDayNote: onEditDayNote, tripPageBuilder: (_) => TripPrepareOverview(story: story, onOpenTab: onOpenTab))`; an undated trip keeps `TripPrepareOverview` alone. In the hero's upcoming branch, a `DecoratedBox` in `tertiaryContainer` with `Radii.pill`, a calendar icon and the existing `trips_story_daysUntil` text in `onTertiaryContainer`. In the summary card, `_Row` gains `String? accentFeatureId` and colours its icon with `resolveFeatureAccent(..., surface: AccentSurface.list, featureId: accentFeatureId) ?? primary`. The new trip page passes `showMap: false`.
- [ ] **Step 4: Run** the five files and `test/features/trips/presentation/pages/trip_detail_page_new_test.dart`, `test/features/trips/presentation/pages/trip_detail_undated_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(trips): planned trips get the day timeline and a map banner`.

### Task 10: Whole-range checks and wrap-up

- [ ] **Step 1:** In the throwaway screenshot test (untracked), add cases: one trip with one site; 300 trips (shared badge); a 30-site liveaboard; a long trip name; a two-day and a three-week planned trip; a planned trip with no planned dives. Render each at phone and desktop width and look at every image. Fix what is wrong in the owning task's files, with a test, and commit `fix(trips): <what>`.
- [ ] **Step 2:** `dart format .`, then `flutter analyze` with no issues.
- [ ] **Step 3:** Run every test file this plan created or changed, by path, in one `flutter test <files>` command under `timeout 900`. Expected: PASS.
- [ ] **Step 4:** Capture the after shots with `--dart-define=STAGE=after` and real tiles (`HttpOverrides.global = null`, a scratchpad tile cache, 40 rounds of `runAsync` + `pump`), copy them to the scratchpad, then delete `test/_pr_shots/` and confirm `git status` shows it gone.
