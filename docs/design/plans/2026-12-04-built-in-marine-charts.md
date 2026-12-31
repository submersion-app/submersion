# Built-in Marine Charts Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in one session (never subagents). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Put a Nautical basemap, Seamarks, NOAA charts and view-following depth contours (fixed scale, labelled lines) on every interactive map, switched from one layers menu and saved offline with region downloads.

**Architecture:** One shared layer stack (`submersionMapLayers`) replaces every map's hand-built `TileLayer`, so layer order, native-zoom caps and the thumbnail rule live in one file. Overlay switches are synced per-diver settings next to `mapStyle`. The depth layer picks bathymetry squares from a fixed lattice of quantized cells under the view, renders each clipped PNG through the existing overlay renderer, and draws depth labels in a separate screen-space layer.

**Tech Stack:** Flutter, flutter_map 8.2.2 (`TileLayer`, `WMSTileLayerOptions`, `OverlayImageLayer`, `MapCamera`), flutter_map_tile_caching 10.1.1, Riverpod, Drift (app DB and `LocalCacheDatabase`).

**Spec:** `docs/design/specs/2026-12-04-built-in-marine-charts-design.md` (issue #5356)

## Global Constraints

- No em dashes or en dashes as prose punctuation anywhere (code, comments, docs, strings, commits).
- No mention of any AI tool in commits, PR text or code.
- UI colours, type, spacing and radii come from `docs/developer/ui-conventions.md` APIs, never literals.
- Files stay under 800 lines; `before_open.dart` and `database.dart` get no new tables or rungs (tables in `lib/core/database/tables/`, rungs in `migrations/`).
- Every new string goes into all 12 ARB locales (ar, de, en, es, fr, he, hu, it, ja, nl, pt, zh), then `flutter gen-l10n`.
- Depth figures (labels, NOAA soundings) follow `settings.depthUnit`.
- Defaults are off for fresh and existing rows; no backfill.
- Ocean Base and Ocean Reference: native zoom capped at 13. Nautical map max zoom: 17.
- NOAA endpoint: `https://gis.charttools.noaa.gov/arcgis/rest/services/MCS/NOAAChartDisplay/MapServer/exts/MaritimeChartService/MapServer/export`, `DisplayDepthUnits` 1 metres, 2 feet.
- Seamarks: `https://tiles.openseamap.org/seamark/{z}/{x}/{y}.png`, browse cache only, never in a region download.
- Credits: Nautical "Esri, Garmin, GEBCO, NOAA NGDC, and other contributors"; seamarks "OpenSeaMap contributors"; NOAA "NOAA Office of Coast Survey. Not for navigation."
- Depth: draws from zoom 12; at most 16 squares per view, 4 in flight, nearest centre first; fixed ramp `rampMaxDepthMeters ?? 60`.
- Region depth pins: at most 400 squares per region.
- Run only the test files you add or change, by path. `dart format .` and `flutter analyze` before each commit.
- Delete `test/_pr_shots/` before the first push (it is the uncommitted screenshot harness; never stage it).

## Review Focus

1. **A unit switch with a map open.** Expected: NOAA tiles and contour labels redraw in the new unit; no tile in the old unit is served from cache. Test in Task 3 (URL differs by unit) and Task 7 (label text follows `depthUnit`).
2. **Nautical past zoom 13 anywhere** (map, thumbnail, dive list header tile, seascape drape). Expected: no z14+ Ocean URL is ever built. Tests in Task 1 (`tileUrl` clamps, terrain imagery zoom) and Task 3 (`maxNativeZoom` on both layers).
3. **High latitude and the antimeridian** (Svalbard 78N, Fiji at 180). Expected: the lattice covers the view with no gap, longitudes wrap into [-180, 180), no zero step. Test in Task 6.
4. **A downloaded region after an app update bumps `selectionGeneration`, offline.** Expected: the pinned square still draws. Test in Task 9.
5. **A rotated map.** Expected: labels stay upright and the lattice covers the rotated view's bounds. Test in Task 7 (placement angle normalised) and Task 6 (uses `camera.visibleBounds`).

---

### Task 1: Nautical map style

**Files:**
- Modify: `lib/core/constants/map_style.dart`, `lib/core/constants/map_tile_config.dart`, `lib/features/maps/presentation/widgets/map_style_labels.dart`, `lib/features/bathymetry/data/terrain_imagery_service.dart`, `lib/features/dive_log/presentation/pages/dive_list_page.dart:74-78`, `lib/l10n/arb/app_*.arb`
- Test: `test/core/constants/map_tile_config_test.dart` (create or extend), `test/features/bathymetry/data/terrain_imagery_service_test.dart` (extend)

**Interfaces:**
- Produces: `MapStyle.nautical`; `MapTileConfig.nativeMaxZoom(MapStyle) -> int` (13 for nautical, `maxZoom` otherwise); `MapTileConfig.labelsUrlTemplate(MapStyle) -> String?` (Ocean Reference for nautical, null otherwise); `MapTileConfig.tileUrl` clamps `z` to `nativeMaxZoom`; l10n key `settings_appearance_mapStyle_nautical` ("Nautical"); icon `Icons.sailing_outlined`.

- [ ] **Step 1: Write the failing tests**

```dart
test('nautical uses Esri Ocean Base with labels above it', () {
  expect(MapTileConfig.urlTemplate(MapStyle.nautical),
      'https://services.arcgisonline.com/ArcGIS/rest/services/Ocean/World_Ocean_Base/MapServer/tile/{z}/{y}/{x}');
  expect(MapTileConfig.labelsUrlTemplate(MapStyle.nautical),
      'https://services.arcgisonline.com/ArcGIS/rest/services/Ocean/World_Ocean_Reference/MapServer/tile/{z}/{y}/{x}');
  expect(MapTileConfig.labelsUrlTemplate(MapStyle.openStreetMap), isNull);
});
test('nautical caps native zoom at 13 and lets the map zoom to 17', () {
  expect(MapTileConfig.nativeMaxZoom(MapStyle.nautical), 13);
  expect(MapTileConfig.maxZoom(MapStyle.nautical), 17);
  expect(MapTileConfig.nativeMaxZoom(MapStyle.openStreetMap), 19);
});
test('tileUrl never asks Ocean for a placeholder zoom', () {
  expect(MapTileConfig.tileUrl(MapStyle.nautical, 15, 100, 200), contains('/tile/13/'));
});
test('nautical credit', () {
  expect(MapTileConfig.attribution(MapStyle.nautical),
      'Esri, Garmin, GEBCO, NOAA NGDC, and other contributors');
});
test('fromName round trips nautical', () {
  expect(MapStyle.fromName('nautical'), MapStyle.nautical);
});
```

`tileUrl` clamping a z15 request to z13 also rescales x and y (shift right by `z - 13`); assert the exact URL for (15, 100, 200) is `.../tile/13/50/25`.

Terrain imagery test: for a grid at nautical, `imageryZoomFor` is called with `maxZoom: 13` (assert every fetched URL has `/tile/<=13/`).

- [ ] **Step 2: Run them to verify they fail**

Run: `flutter test test/core/constants/map_tile_config_test.dart test/features/bathymetry/data/terrain_imagery_service_test.dart`
Expected: FAIL, `nautical` not defined.

- [ ] **Step 3: Implement**

Add the enum value last (stored by name, order is free). `terrain_imagery_service.dart:49` passes `nativeMaxZoom`. `dive_list_page._tileUrl` goes through `MapTileConfig.tileUrl`, which now clamps. Add the label and icon arms and the ARB key in all locales.

- [ ] **Step 4: Run the tests to verify they pass**, then `flutter analyze` (every exhaustive `switch` on `MapStyle` now needs its arm; fix each).

- [ ] **Step 5: Commit** `feat(maps): add the Nautical map style`

---

### Task 2: Synced overlay switches

**Files:**
- Modify: `lib/core/database/tables/diver_tables.dart`, `lib/core/database/database.dart` (bump `currentSchemaVersion` to the next free number, add it to `migrationVersions` with a comment; the floor does not move), `lib/core/database/migrations/ladder/rungs_v340_onward.dart`, `lib/core/database/migrations/before_open_settings_columns.dart`, `lib/core/database/migrations/app_database_migrations.dart`, `lib/features/settings/presentation/providers/settings_providers.dart`, `lib/features/settings/data/repositories/diver_settings_repository.dart`, `lib/features/settings/presentation/conflicts/catalogue/diver_settings_fields.dart`, ARB files
- Create: `lib/core/database/migrations/helpers/map_overlay_migrations.dart`
- Regenerate: `dart run build_runner build --delete-conflicting-outputs` (unfiltered, in the background), `dart run tool/generate_sql_column_notes.dart`
- Test: `test/core/database/migration_v412_map_overlays_test.dart` (use the actual number), `test/core/services/sync/sync_diver_settings_fallback_test.dart` (extend), `test/features/settings/presentation/providers/settings_notifier_map_overlays_test.dart`

Precedent: the deco zone switch in commit `bf2e20a7244` touches exactly these files. Before choosing the number, check `gh pr list --state open --search "currentSchemaVersion"` diffs for a claimed number and take the next one after it.

**Interfaces:**
- Produces: `AppSettings.mapSeamarks`, `AppSettings.mapNoaaCharts` (`bool`, default false, in `copyWith`); `SettingsNotifier.setMapSeamarks(bool)`, `setMapNoaaCharts(bool)`; columns `diver_settings.map_seamarks`, `map_noaa_charts` (`INTEGER NOT NULL DEFAULT 0 CHECK (... IN (0, 1))`); conflict fields `mapSeamarks`, `mapNoaaCharts` with l10n `settings_conflict_field_mapSeamarks` ("Seamarks"), `settings_conflict_field_mapNoaaCharts` ("NOAA charts").

- [ ] **Step 1: Write the failing tests** (mirror `migration_v410_deco_zone_test.dart`): the version is in the ladder and is not the floor; a database at the previous version gains both columns defaulting to 0; an existing row keeps 0; the rung and the backstop are idempotent. Notifier test: `setMapSeamarks(true)` then reading `state.mapSeamarks` is true and the repository row has `map_seamarks = 1`. Sync fallback: a remote diver_settings payload missing both fields applies with both false.
- [ ] **Step 2: Run them to verify they fail.**
- [ ] **Step 3: Implement** following the precedent file by file; `_assertMapOverlayColumns()` is called from the rung and the before-open backstop.
- [ ] **Step 4: Run the tests to verify they pass**; `flutter analyze`.
- [ ] **Step 5: Commit** `feat(settings): save the seamarks and NOAA chart switches per diver`

---

### Task 3: Shared layer stack, Nautical labels, Seamarks and NOAA layers

**Files:**
- Create: `lib/features/maps/presentation/widgets/submersion_map_layers.dart` (replaces `submersion_tile_layer.dart`, deleted), `lib/features/maps/presentation/widgets/chart_overlay_layers.dart` (seamark and NOAA `TileLayer` builders), `lib/features/maps/domain/noaa_chart_wms.dart`
- Modify: `lib/features/maps/presentation/providers/map_tile_providers.dart`, `lib/features/maps/presentation/widgets/map_attribution.dart`, every `TileLayer(` call site listed below
- Test: `test/features/maps/domain/noaa_chart_wms_test.dart`, `test/features/maps/presentation/widgets/submersion_map_layers_test.dart`, `test/features/maps/presentation/widgets/map_attribution_test.dart`

**Interfaces:**
- Produces:
  - `enum MapOverlayScope { none, depthOnly, all }`
  - `List<Widget> submersionMapLayers(WidgetRef ref, {MapOverlayScope overlays = MapOverlayScope.all, double? maxZoomOverride, TileDisplay tileDisplay = const TileDisplay.fadeIn()})`: order basemap, Ocean Reference (nautical only), depth (Task 6 widget `DepthContoursLayer`, and `DepthContourLabelsLayer` from Task 7, when `depthOnly` or `all` and the switch is on), NOAA (`all` and on), seamarks (`all` and on). Every basemap `TileLayer` sets `maxNativeZoom: MapTileConfig.nativeMaxZoom(style)`.
  - `WMSTileLayerOptions noaaChartWmsOptions({required DepthUnit unit})` with `baseUrl` the export endpoint plus `?`, `otherParameters` `f=image`, `size=256,256`, `bboxSR=3857`, `imageSR=3857`, `format=png`, `transparent=true`, `display_params` JSON with `DisplayDepthUnits` 1 or 2, `crs: Epsg3857()`.
  - `String noaaChartCacheKey(DepthUnit unit)` (the template string used for `TileCacheService.tileProviderFor` and the region download), distinct per unit.
  - `mapAttributionsProvider` family on `MapOverlayScope` returning `List<String>` (basemap credit, then NOAA and seamark credits when on and in scope). `MapAttribution({MapOverlayScope overlays = MapOverlayScope.all})`.
- Seamarks draw from zoom 9 (`minZoom: 9`, `maxNativeZoom: 18`); NOAA from zoom 8 (`maxNativeZoom: 17`). Both `userAgentPackageName: 'app.submersion'` and the browse provider.

Call sites and their scope:
- `all`: dive_center_detail_page, dive_center_map_page, dive_center_map_content, dive_locations_map, dive_map_content, site_detail_page_fullscreen_scape, site_map_page, catalogue_site_map_strip, location_picker_map, match_sites_map, site_map_content, gps_track_detail_page, gps_track_empty_map, dive_activity_map_page, region_picker_page, species_map_page, media_map_content, nav_track_align_page, nav_track_detail_page, tracks_overview_map, trip_day_map.
- `depthOnly`: site_detail_page (the 200 px card).
- `none`: dashboard conditional_panels, outing_sites_map, site_list_tile, gps_track_thumbnail, species_where_seen_section.
- Untouched: `region_download_layer.dart`, `tile_cache_service.dart`, `gbif_occurrence_layer.dart` (species data, not a basemap).
- Remove each host's `BathymetryDepthOverlayLayer` (the stack now carries depth); its widget file goes in Task 6.

- [ ] **Step 1: Write the failing tests**

```dart
test('NOAA asks for metres for a metric diver and feet otherwise', () {
  final m = noaaChartWmsOptions(unit: DepthUnit.meters);
  final f = noaaChartWmsOptions(unit: DepthUnit.feet);
  expect(m.otherParameters['display_params'], contains('"value":1'));
  expect(f.otherParameters['display_params'], contains('"value":2'));
  expect(noaaChartCacheKey(DepthUnit.meters), isNot(noaaChartCacheKey(DepthUnit.feet)));
});
test('a NOAA tile URL hits the export endpoint with a 3857 bbox', () { /* build a TileLayer with the options, getTileUrl for (z12,x1118,y1756), assert path ends /MapServer/export, query has bbox with 4 numbers, bboxSR=3857, f=image */ });
```

Widget tests (pump a `FlutterMap` with the stack under overridden settings):
- `layers come in order basemap, labels, NOAA, seamarks` for nautical with both switches on: the `TileLayer`s' `urlTemplate`/`wmsOptions` in child order.
- `thumbnails get the basemap only` (`none` with every switch on: one `TileLayer`).
- `depthOnly shows no NOAA or seamarks`.
- `every Ocean layer caps native zoom at 13` (`maxNativeZoom == 13` on both nautical layers).
- Attribution: nautical with seamarks on lists the Esri and OpenSeaMap credits; `none` lists the basemap only.

- [ ] **Step 2: Run them to verify they fail.**
- [ ] **Step 3: Implement** the stack and migrate every call site above (a call site spreads `...submersionMapLayers(ref, overlays: ...)` where it had its `TileLayer`, and passes the same scope to its `MapAttribution`).
- [ ] **Step 4: Run the new tests plus each touched page's existing test file by path**; `flutter analyze`.
- [ ] **Step 5: Commit** `feat(maps): one layer stack with Nautical labels, seamarks and NOAA charts`

---

### Task 4: Layers menu and Settings switches

**Files:**
- Create: `lib/features/maps/presentation/widgets/map_layers_button.dart` (replaces `map_style_button.dart`, deleted with its test moved)
- Modify: `map_corner_controls.dart`, `lib/features/settings/presentation/widgets/appearance_settings_tiles.dart`, `site_map_page.dart` and `nav_track_align_page.dart` app bars, ARB files, `docs/user/settings.md`
- Delete: `lib/features/bathymetry/presentation/depth_overlay_toggle_button.dart` and its test; drop `maps_depthOverlay_show` / `_hide` from every ARB if nothing else uses them
- Test: `test/features/maps/presentation/widgets/map_layers_button_test.dart`, `appearance_settings_tiles_test.dart` (extend), `map_corner_controls_test.dart`, `site_map_page_test.dart` (update)

**Interfaces:**
- Consumes: Task 1 `MapStyle.nautical`; Task 2 setters; existing `setSeascapeAppearance` for depth (`appearance.copyWith(mapDepthOverlay: v)`).
- Produces: `MapLayersButton` (`ConsumerWidget`, a `MenuAnchor` on the existing 44 px round raised button, tooltip `maps_layers_tooltip` "Map layers"). Menu width `math.min(320, screenWidth - 32)` as in `SpeciesMapLayersButton`.
- New l10n: `maps_layers_tooltip` "Map layers", `maps_layers_basemap` "Basemap", `maps_layers_chartOverlays` "Chart overlays", `maps_overlay_seamarks` "Seamarks", `maps_overlay_seamarks_hint` "Buoys, lights and wrecks", `maps_overlay_noaa` "NOAA charts", `maps_overlay_noaa_hint` "US waters only", `maps_overlay_depth` "Depth contours", `maps_overlay_depth_hint` "Zoom in near the coast".

- [ ] **Step 1: Write the failing tests**: opening the menu shows the four basemaps as radio items with the current one selected; tapping Nautical calls `setMapStyle(MapStyle.nautical)` and keeps the menu open; toggling each switch writes its setting (`mapSeamarks`, `mapNoaaCharts`, `seascapeAppearance.mapDepthOverlay`); each hint text is shown; at 360 px wide the menu is 328 px. Appearance tiles: the three switches show current state and write the same settings. Site map page: no `DepthOverlayToggleButton` in the app bar.
- [ ] **Step 2: Run them to verify they fail.**
- [ ] **Step 3: Implement.** Switch rows use `SwitchListTile`-style rows from the conventions doc; the menu stays open on toggle (`closeOnActivate: false`).
- [ ] **Step 4: Run the tests to verify they pass**; `flutter analyze`.
- [ ] **Step 5: Commit** `feat(maps): a layers menu with chart overlay switches`

---

### Task 5: Fixed depth scale, map contour levels, clipped squares

**Files:**
- Modify: `lib/features/bathymetry/presentation/bathymetry_overlay_image.dart`, `lib/features/bathymetry/presentation/bathymetry_overlay_providers.dart`
- Create: `lib/features/bathymetry/domain/map_contour_levels.dart`
- Test: `test/features/bathymetry/domain/map_contour_levels_test.dart`, `test/features/bathymetry/presentation/bathymetry_overlay_image_test.dart` (extend)

**Interfaces:**
- Produces:
  - `const double kMapDepthScaleDefaultMeters = 60;`
  - `double mapDepthScaleMeters(SeascapeAppearance a) => a.rampMaxDepthMeters ?? kMapDepthScaleDefaultMeters;`
  - `List<ResolvedContourLevel> mapContourLevels({required double scaleMaxMeters, required double gridMaxDepthMeters, required double displayUnitInMeters, required String depthSymbol, required SeascapeAppearance appearance})`: Custom mode returns `resolvedContourLevels`' custom list unchanged. Auto takes `step` and the major rule from `resolvedContourLevels(maxDepthMeters: scaleMaxMeters, ...)` and emits levels `k * step` for k = 1 up to `floor(gridMaxDepthMeters / (step * unit))`, majors every 5th, labels formatted the same way.
  - `buildBathymetryOverlay` gains `required double rampMaxMeters`, `required List<ResolvedContourLevel> levels`, `LatLngBounds? clip`. With `clip`, the image covers only the clip (pixel window computed from the grid geometry) and `BathymetryOverlayData.bounds == clip`.
  - `BathymetryOverlayData.labelPaths: List<ContourLabelPath>`; `class ContourLabelPath { final List<LatLng> points; final String label; final bool isMajor; }`, polylines converted from image space to `LatLng` and clipped to `clip`.
  - `mapDepthSquareProvider` = `FutureProvider.family<BathymetryOverlayData?, MapDepthSquare>` where `class MapDepthSquare { final ({double lat, double lon}) cell; final LatLngBounds clip; }` with value equality (Task 6 produces these).

- [ ] **Step 1: Write the failing tests**

```dart
test('auto levels take their step from the scale, not the square', () {
  final shallow = mapContourLevels(scaleMaxMeters: 60, gridMaxDepthMeters: 12, /* metres, auto */);
  final deep = mapContourLevels(scaleMaxMeters: 60, gridMaxDepthMeters: 100, /* same */);
  expect(shallow.map((l) => l.depthMeters), [5, 10]);
  expect(deep.first.depthMeters, 5);
  expect(deep.last.depthMeters, 100); // lines continue past the 60 m scale
});
test('feet divers get a feet step', () { /* scale 60 m, unit 0.3048: step 20 ft, labels end in "ft" */ });
test('custom levels are used as set', () { /* custom [3, 18] returned as is */ });
```

Image test: two grids of different maximum depth rendered with the same `rampMaxMeters` give the same pixel colour for a cell at 20 m. A clipped render returns `bounds == clip` and an image whose size matches the clip window. Label paths lie inside `clip`.

- [ ] **Step 2: Run them to verify they fail.**
- [ ] **Step 3: Implement.** Keep `bathymetryOverlayProvider` working for any remaining caller until Task 6 removes it.
- [ ] **Step 4: Run the tests to verify they pass.**
- [ ] **Step 5: Commit** `feat(bathymetry): one depth scale and contour step across map squares`

---

### Task 6: Depth that follows the view

**Files:**
- Create: `lib/features/bathymetry/domain/depth_lattice.dart`, `lib/features/bathymetry/presentation/depth_contours_layer.dart`
- Delete: `lib/features/bathymetry/presentation/bathymetry_depth_overlay_layer.dart` and its test
- Test: `test/features/bathymetry/domain/depth_lattice_test.dart`, `test/features/bathymetry/presentation/depth_contours_layer_test.dart`

**Interfaces:**
- Produces:
  - `const double kDepthMinZoom = 12; const int kDepthMaxSquares = 16; const int kDepthMaxInFlight = 4;`
  - `List<MapDepthSquare> depthSquaresForView({required LatLngBounds visible, required LatLng center, required double zoom, int maxSquares = kDepthMaxSquares})`: empty below `kDepthMinZoom`. Latitude step `0.06` degrees; longitude step per lattice row `max(0.02, floor(spanDeg / 0.02) * 0.02)` where `spanDeg = 8000 / (111320 * cos(|row latitude| + half the latitude step, in radians))`. Lattice points are integer multiples of their step, so the same point is chosen for any view. Each square's `clip` is its lattice tile (point plus or minus half a step), its `cell` the point. Longitudes normalised into [-180, 180). Sorted by distance from `center`, truncated to `maxSquares`.
  - `DepthContoursLayer` (`ConsumerStatefulWidget`, placed inside `FlutterMap.children` by the stack): reads `MapCamera.of(context)`, recomputes squares 250 ms after the camera stops, keeps at most `kDepthMaxInFlight` `mapDepthSquareProvider` reads pending (queue in nearest-first order), and draws finished squares in one `OverlayImageLayer`. Exposes the finished `labelPaths` to Task 7 through `depthLabelPathsProvider` (a `StateProvider<List<ContourLabelPath>>` scoped per map by a `ProviderScope` the stack adds, or a `ValueNotifier` passed down: choose one and keep it private to these two files).

- [ ] **Step 1: Write the failing tests**

```dart
test('nothing below zoom 12', () { expect(depthSquaresForView(visible: b, center: c, zoom: 11.9), isEmpty); });
test('caps at 16, nearest first', () { /* desktop-sized bounds at zoom 12: length 16, distances non-decreasing */ });
test('the same lattice point for overlapping views', () { /* two views sharing an area share the cell keys there */ });
test('tiles meet without gaps or overlap', () { /* union of clips covers a small visible box; no two clips intersect in area */ });
test('high latitude', () { /* 78N: lon step > 0.02, coverage holds */ });
test('antimeridian', () { /* view spanning 179.9E..179.9W: cells on both sides, all lons in [-180, 180) */ });
```

Widget test: with a stub `mapDepthSquareProvider`, moving the camera fires reads only after the debounce, never more than 4 pending at once, and the overlay images' bounds equal the squares' clips. The switch off: the layer builds nothing.

- [ ] **Step 2: Run them to verify they fail.**
- [ ] **Step 3: Implement**, wire into `submersionMapLayers`, remove `bathymetryOverlayProvider` if no caller is left.
- [ ] **Step 4: Run the tests (and the six former host pages' test files) by path.**
- [ ] **Step 5: Commit** `feat(bathymetry): depth contours follow the map view`

---

### Task 7: Labels along the contour lines

**Files:**
- Create: `lib/features/bathymetry/domain/contour_label_placement.dart`, `lib/features/bathymetry/presentation/depth_contour_labels_layer.dart`
- Test: `test/features/bathymetry/domain/contour_label_placement_test.dart`, `test/features/bathymetry/presentation/depth_contour_labels_layer_test.dart`

**Interfaces:**
- Consumes: `ContourLabelPath` (Task 5), the label paths from Task 6.
- Produces:
  - `class PlacedLabel { final Offset center; final double angle; final String text; }`
  - `List<PlacedLabel> placeContourLabels({required List<({List<Offset> points, String text, bool isMajor})> lines, required Size Function(String text) measure, required Size viewport, double spacing = 280})`: walks each screen-space line, proposes a label every `spacing` px of path length starting at `spacing / 2`, needs a straight-enough run at least the label's width (skip otherwise), angle from that run normalised into (-pi/2, pi/2] so text is never upside down, drops a label whose rotated box (use its axis-aligned bound inflated by 4 px) overlaps an accepted one or leaves the viewport. Majors are placed first.
  - `DepthContourLabelsLayer`: projects the label paths with `MapCamera.latLngToScreenOffset`, calls `placeContourLabels`, paints text with a halo (stroke behind fill) using theme text style and colours, and is not wrapped in the map's rotation transform, so text stays screen-aligned.

- [ ] **Step 1: Write the failing tests**: with labels measured 60 px wide, a horizontal line 1000 px long gets 3 labels at x = 140, 420, 700 (the fourth, at 980, would run off the line); a right-to-left line yields angle 0, not pi; two crossing lines never yield overlapping boxes; with one major and one minor line competing for the same spot, the major wins; a line shorter than the label gets none; a 30 degree rotated camera still gives angles in (-pi/2, pi/2]. Layer test: labels show "10 m" for a metric diver and "30 ft" for a feet diver with the same paths.
- [ ] **Step 2: Run them to verify they fail.**
- [ ] **Step 3: Implement**; add the layer to the stack directly above `DepthContoursLayer`.
- [ ] **Step 4: Run the tests to verify they pass.**
- [ ] **Step 5: Commit** `feat(bathymetry): write depths along the contour lines`

---

### Task 8: Region downloads carry chart layers

**Files:**
- Modify: `lib/features/maps/data/services/tile_cache_service.dart`, `lib/features/maps/data/services/region_download_layer.dart`, `lib/features/maps/presentation/providers/offline_map_providers.dart`, `lib/features/maps/presentation/widgets/region_download_dialog.dart`, ARB files
- Test: `test/features/maps/data/services/region_download_layer_test.dart`, `test/features/maps/presentation/widgets/region_download_dialog_limits_test.dart` (extend), a new `test/features/maps/data/services/region_download_plan_test.dart`

**Interfaces:**
- Produces:
  - `class RegionTileSource { final String cacheKey; final String? urlTemplate; final WMSTileLayerOptions? wms; final int maxNativeZoom; }`
  - `List<RegionTileSource> regionTileSources({required MapStyle style, required bool noaa, required DepthUnit unit})`: basemap (plus Ocean Reference for nautical, both capped at 13), plus NOAA when on. Seamarks never.
  - `regionDownloadTileLayer({required RegionTileSource source, required double maxZoom, EffectiveProxy? proxy})` builds either form; `socks5BlocksRegionDownload` takes the source.
  - `TileCacheService.estimateTileCount(..., required List<RegionTileSource> sources)` sums per source with `maxZoom` clamped to each source's cap; `downloadRegion(..., required List<RegionTileSource> sources)` runs them one after another into the region's one store, reporting combined progress (`totalTiles` is the sum, `downloadedTiles` accumulates). Cancel, pause and discard keep working across the sequence.
  - New l10n: `maps_download_seamarksOnline` "Seamarks stay online only".

- [ ] **Step 1: Write the failing tests**: `regionTileSources` for nautical with NOAA on and feet gives three sources (Ocean Base, Ocean Reference, NOAA feet) with caps 13, 13, 17; OSM with NOAA off gives one; seamarks never appear whatever the switch. Dialog: with seamarks on, the note "Seamarks stay online only" shows; the estimate the dialog shows equals the sum the stub service returns for all sources.
- [ ] **Step 2: Run them to verify they fail.**
- [ ] **Step 3: Implement.** The dialog stops reading `mapTileUrlProvider` and builds the sources from settings.
- [ ] **Step 4: Run the tests to verify they pass.**
- [ ] **Step 5: Commit** `feat(maps): region downloads save Nautical and NOAA chart tiles`

---

### Task 9: Downloaded depth pinned to its region

**Files:**
- Create: `lib/core/database/local_cache_bathymetry_pins_table.dart` (table `BathymetryRegionPins`: `regionId TEXT`, `cacheKey TEXT`, primary key both), `lib/features/bathymetry/data/bathymetry_region_pins.dart`
- Modify: `lib/core/database/local_cache_database.dart` (register the table, `schemaVersion` 27, `if (from < 27) await m.createTable(bathymetryRegionPins);`), `lib/features/bathymetry/data/bathymetry_cache_budget.dart`, `lib/core/services/storage/local_cache_sweep.dart`, `lib/features/bathymetry/data/bathymetry_repository.dart`, `offline_map_providers.dart` (download and delete), `region_download_dialog.dart`, ARB files
- Test: `test/features/bathymetry/data/bathymetry_region_pins_test.dart`, `test/features/bathymetry/data/bathymetry_cache_budget_test.dart` (extend), `test/core/services/storage/local_cache_sweep_test.dart` (extend), `test/features/bathymetry/data/bathymetry_repository_test.dart` (extend)

**Interfaces:**
- Consumes: `depthSquaresForView` lattice (Task 6), with a variant over the region's bounds.
- Produces:
  - `const int kRegionDepthMaxSquares = 400;`
  - `List<MapDepthSquare> depthSquaresForRegion(LatLngBounds region)`: every lattice square intersecting the region, nearest the region centre first, truncated to 400; `bool regionDepthIsPartial(LatLngBounds region)`.
  - `class BathymetryRegionPinStore { Future<void> pin(String regionId, Iterable<String> keys); Future<void> releaseRegion(String regionId); Future<Set<String>> pinnedKeys(); }`; `releaseRegion` deletes the region's pins and then the cache rows no remaining pin holds that `isCurrentKey` rejects.
  - Budget: pinned rows count toward neither the total nor the eviction candidates. Sweep: pinned rows are never deleted as superseded.
  - Repository: when a key misses and the fetch fails transiently, `_load` returns the newest pinned row for the same quantized cell and span under any generation.
  - The download notifier, after tiles finish and when depth is on, fetches each region square through `BathymetryRepository.getGrid` (4 at a time), pins the keys that resolved to `ok`, then records the region. `deleteRegion` and clear-all call `releaseRegion` after `deleteRegionTiles`.
  - New l10n: `maps_download_depthSquares` "Depth: {count} squares", `maps_download_depthPartial` "Depth covers only the middle of this area".

- [ ] **Step 1: Write the failing tests**: pinned rows survive `evictBathymetryCacheOverBudget` at a budget of 0 and are not counted in its total; a pinned row with an old generation survives the sweep; releasing one of two regions that pin the same key keeps the row, releasing both deletes it; with the network failing and only an older-generation pinned row present, `getGrid` returns that grid; a 300 by 300 km region gives 400 squares and `regionDepthIsPartial` true, a 20 km region gives fewer and false; the dialog shows the partial note for the big region.
- [ ] **Step 2: Run them to verify they fail.**
- [ ] **Step 3: Implement.** Regenerate `local_cache_database.g.dart` with build_runner (unfiltered).
- [ ] **Step 4: Run the tests to verify they pass**; `flutter analyze`.
- [ ] **Step 5: Commit** `feat(bathymetry): keep a downloaded region's depth offline`

---

### Task 10: User docs and final checks

**Files:**
- Modify: `docs/user/dive-sites.md` (a "Map layers and charts" section: the menu, the four layers, US-only NOAA, zoom 12 for depth, labels in your unit, what is saved offline, not for navigation), `docs/user/settings.md` (Map Style row gains Nautical; three new rows), the line at `docs/user/dive-sites.md:134`

- [ ] **Step 1: Write the docs** (no em dashes; check with `grep -nP "\x{2014}|\x{2013}"` on the changed files).
- [ ] **Step 2: Capture the after screenshots** with the uncommitted `test/_pr_shots/marine_charts_shots_test.dart` (`--dart-define=STAGE=after`; add after-only shots: Nautical with seamarks, NOAA and depth on at Key Largo zoom 13 in light and dark, phone and desktop), then delete `test/_pr_shots/`.
- [ ] **Step 3: Run `dart format .` and `flutter analyze`**; expected: no issues.
- [ ] **Step 4: Commit** `docs(maps): explain the chart layers`
