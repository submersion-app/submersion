# Unified 3D Terrain, Slice 5: Sea Sites in the Lake Renderer Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** With the build flag `SEA_TERRAIN` on, a dive site, dive or track whose place has depth data opens in the lake renderer, drawn from the sea terrain of slices 2 and 4. With the flag off, which is the default, every screen behaves as it does today.

**Architecture:** The lake scene stops taking a `LakeWater` and takes a `SceneGround`: a pack lake or a place at sea. One provider resolves a ground into what the scene draws (the terrain description, the credit, what a status report is about). The four places that choose between the lake renderer and the seascape gain a second question after "is there a pack lake": "is there a sea ground". Everything sea specific lives in new files; the contributor's files change only where they named a lake.

**Tech Stack:** Flutter, Dart, Riverpod, flutter_scene 0.24 (Flutter GPU), flutter_test, fake_async.

**Spec:** `docs/design/specs/2026-12-27-unified-3d-terrain-view-design.md`, sections "5. Sites use it", "Rollout", "4. True to scale" and the overlay paragraph of section 1. Slice 5 of the Delivery section.

## Global Constraints

- Starting state is this branch at `79b03934c1f`: pull request #6223's tip plus slices 1, 2 and 4.
- With `SEA_TERRAIN` off nothing changes: no provider of this slice is read by a screen, and every existing test passes unchanged in meaning.
- Opening a sea site makes no request the seascape would not make. The own square is read from `bathymetryGridProvider`, which every chooser already watches.
- The order of choice, where the lake renderer is offered and not found unsupported: a pack lake whose terrain loads; else, with the flag on, a place whose own square has data and whose sea terrain has not failed; else today's seascape, messages or fallback.
- A sea terrain that reports `failed` or `empty` gives way to the seascape, and is tried again when the network comes back or a view opens anew, as a pack lake is.
- True to scale: `lakeExaggerationOf(override)`, 1.0 without an override, and the appearance sheet starts its slider from 1.0.
- The pack lake path keeps its behaviour: an offline copy is still waited for and read in place of the published archive, a damaged tile is still dropped, a failed load still reports to `lakeTerrainMissNotifierProvider`.
- No new user-facing strings. The scene's existing messages serve both grounds.
- Files stay under 800 lines. `lake_terrain_view.dart` is 761 and `terrain_streamer.dart` 781: this slice adds at most three lines to the streamer and none to the view.
- The lake renderer cannot run in a widget test. Tests replace `LakeTerrainView.initializeRenderer` (`withoutFlutterGpu`, `withRendererLoading`) and report a status by calling the view's `onStatus`, as the existing tests do. What only a running view does is checked by reading.
- No em dashes or en dashes as prose punctuation anywhere. No mention of any AI tool in commits, PR text or code.
- Run only the test files this plan names, by path, at most 15 in one run. `dart format .` and `flutter analyze` before each commit.

## Decisions this plan makes

| Question | Chosen | Why |
| --- | --- | --- |
| One scene or two | One: `SiteLakeScene` takes a ground | A second scene would miss every tool the lake scene gains (compass, read-out and measuring arrived in one day). |
| How far the camera may travel at sea | 30 km from the place: the terrain's box | Hosts start the camera at the place, so the box only sets its room. No camera code changes. |
| Other sites shown at sea | The diver's sites within that same 30 km | "The sites near the place", and no further than the camera can go. |
| The credit at sea | The sources of the grids drawn in any open view of the place, in the lake scene's credit line and sources sheet | The spec's rule. The five bathymetry sources get an entry each, with the name, licence and link the app's licence page already gives them. |
| Tile activity | A tile source can say it is loading; the streamer counts that as busy | The mark then shows while squares and patches load, with one getter. |
| A pinned depth read-out | Read again when the tile under it is rebuilt at the same zoom | At sea a tile changes when a neighbouring grid arrives; a pack lake's never does. |
| The flag | `SEA_TERRAIN`, a `bool.fromEnvironment` that is false by default, read through `seaTerrainOfferedProvider` | The lake map's own pattern. |

## Review Focus

1. The flag is off. No screen may read a sea provider, start a sea request or change what it shows.
2. A site in a pack lake whose terrain failed to load. With the flag on it goes to the sea terrain if its square has data, else to the seascape; with the flag off, to the seascape as today.
3. A sea view reports `failed` (offline, nothing cached) or `empty`. The pane shows the seascape, does not flip back and forth, and tries the sea terrain again when the network returns.
4. A host rebuilds while a sea view is on screen (playback moves, settings change). The view must not start over: same key, same tile source.
5. Two views of one place are open (the card on the site page and the full screen). Each opens its own tiles, both share the loaders, and the credit covers what both draw.

---

### Task 1: The flag, the loaders and the question "is there a sea ground"

**Files:**
- Create: `lib/features/lake_map/presentation/providers/scene_ground.dart`
- Create: `lib/features/lake_map/presentation/providers/sea_terrain_providers.dart`
- Modify: `lib/features/lake_map/data/sea_terrain.dart`
- Test: `test/features/lake_map/presentation/providers/sea_terrain_providers_test.dart`, `test/features/lake_map/data/sea_terrain_test.dart`

**Interfaces:**
- Produces, in `scene_ground.dart`:
  - `sealed class SceneGround extends Equatable { String get id; }`
  - `class LakeGround extends SceneGround { const LakeGround(this.water); final LakeWater water; }` with `id` the water's id.
  - `class SeaGround extends SceneGround { const SeaGround(this.place); final GeoPoint place; }` with `id` equal to `seaTerrainIdOf(place)`.
- Produces, in `sea_terrain.dart`:
  - `String seaTerrainIdOf(GeoPoint place)` (the `'sea:<lat>,<lon>'` string `seaTerrainOf` already builds).
  - `const double kSeaRoamMeters = 30000;` and `seaTerrainOf`'s `bounds` become the box that far around the place. The own square's box still goes to the tiles.
  - `seaSquareLoader` gains `BathymetryGrid? Function(SeaCell cell)? held`: a grid already in memory for a cell is used in place of `getGrid`.
- Produces, in `sea_terrain_providers.dart`:
  - `const seaTerrainFlag = bool.fromEnvironment('SEA_TERRAIN');`
  - `final seaTerrainOfferedProvider = Provider<bool>` (the flag, and `lakeMapOfferedProvider`).
  - `final seaSquareLoaderProvider = Provider<SeaSquareLoader?>` and `final seaPatchLoaderProvider = Provider<SeaPatchSource?>`: null while `bathymetryRepositoryProvider` is null. One of each for the session.
  - `final seaTerrainMissNotifierProvider` (an autoDispose family by ground id, state `bool?`: null no miss, true blank, false out of reach), with `report({required bool blank})`; it clears a miss that was not blank when `lakeNetworkProvider` changes to a network that can be used.
  - `final seaTerrainUnavailableProvider = Provider.autoDispose.family<bool, String>`.
  - `final seaGroundAtProvider = FutureProvider.autoDispose.family<SeaGround?, GeoPoint>`: null with the flag off (without reading anything else), without a grid for the place's own cell, or while the place's sea terrain is unavailable.
  - `final siteSeaGroundProvider = FutureProvider.autoDispose.family<SeaGround?, String>`: the site's location through `seaGroundAtProvider`; null without one.
  - `final sitesNearProvider = FutureProvider.autoDispose.family<List<DiveSite>, GeoPoint>`: the diver's sites within `kSeaRoamMeters`.

- [ ] **Step 1: Write the failing tests**

`sea_terrain_providers_test.dart`, each with a `ProviderContainer` and overrides (`seaTerrainOfferedProvider`, `bathymetryGridProvider`, `siteProvider`, `sitesProvider`, `lakeNetworkProvider`):

1. `'with the flag off no place is a sea ground, and its grid is never read'`: `bathymetryGridProvider` overridden to count reads; `seaGroundAtProvider(place)` resolves to null and the count is 0. (Review Focus 1.)
2. `'a place whose own square has data is a sea ground'`: resolves to `SeaGround(place)`; the grid was read for `BathymetryRepository.quantize(place)`.
3. `'a place without a grid is none'`: the grid provider gives null: null.
4. `'a sea terrain that failed is none until the network returns'`: `report(blank: false)` on the place's id: null; the network stream emits `offline` then `unmetered`: a ground again. `report(blank: true)`: stays null through a network change.
5. `'a site is a sea ground through its location, and none without one'`.
6. `'the sites near a place are the diver's within 30 km'`: sites at 1 km, 29 km and 31 km and one without a location: the first two.
7. `'a ground names its terrain'`: `SeaGround(place).id == seaTerrainOf(place, ...).id`; `LakeGround(water).id == water.id`; two `SeaGround`s of one place are equal.
8. `'the loaders are null without a repository'`: `bathymetryRepositoryProvider.overrideWithValue(null)`: both null.

`sea_terrain_test.dart`:

```dart
test('the camera may roam 30 km from the place, around the place itself', () {
  final terrain = seaTerrainOf(place, load: noWater, loadPatch: noPatch);
  final b = terrain.bounds;
  expect((b.south + b.north) / 2, closeTo(place.latitude, 1e-9));
  expect((b.west + b.east) / 2, closeTo(place.longitude, 1e-9));
  expect((b.north - b.south) * 111320, closeTo(60000, 1));
  expect((b.east - b.west) * 111320 * cos(place.latitude * pi / 180), closeTo(60000, 1));
  // The roots still lie under the own square, not under all that room.
  final tiles = terrain.openTiles();
  expect(tiles.roots.length, lessThanOrEqualTo(9));
  tiles.close();
});

test('a grid already held for a cell is used without asking for it', () async {
  final g = grid(south: 10, west: 20, depth: (_, _) => 3);
  var asks = 0;
  final load = seaSquareLoader(
    getGrid: (_) async { asks++; return null; },
    hasCachedAnswer: (_) async => true,
    held: (cell) => cell == (lat: 10.0, lon: 20.0) ? g : null,
  );
  expect((await load((lat: 10.0, lon: 20.0))).grid, same(g));
  expect(asks, 0);
  await load((lat: 10.06, lon: 20.0));
  expect(asks, 1);
});
```

Slice 2's test of the terrain's box ("a place at sea is a terrain around its own square") keeps its other assertions and loses the four on `bounds`.

- [ ] **Step 2: Run them to see them fail**

Run: `flutter test test/features/lake_map/presentation/providers/sea_terrain_providers_test.dart test/features/lake_map/data/sea_terrain_test.dart`
Expected: FAIL to compile, the two new files are missing.

- [ ] **Step 3: Implement**

`seaSquareLoaderProvider` passes `held: (cell) { final p = bathymetryGridProvider(cell); return ref.exists(p) ? ref.read(p).value : null; }`, `repo.getGrid` and `repo.hasCachedAnswer`. `seaGroundAtProvider` reads `seaTerrainOfferedProvider` first and returns before it watches anything else when that is false. The miss notifier mirrors `LakeTerrainMissNotifier`'s network rule.

- [ ] **Step 4: Run them to see them pass**

Run: the command of Step 2. Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add lib/features/lake_map test/features/lake_map
git commit -m "feat(lake-map): a build flag and the question of whether a place has a sea terrain"
```

---

### Task 2: A ground resolved into what a scene draws

**Files:**
- Create: `lib/features/lake_map/presentation/providers/ground_terrain.dart`
- Create: `lib/features/lake_map/presentation/providers/sea_credit.dart`
- Modify: `lib/features/lake_map/data/sea_terrain.dart`, `lib/features/lake_map/domain/terrain/sea/sea_terrain_tiles.dart`, `sea_squares.dart`, `sea_patches.dart`
- Modify: `lib/features/lake_map/domain/terrain/terrain_tile_source.dart`, `lib/features/lake_map/presentation/render/terrain_streamer.dart`
- Test: `test/features/lake_map/presentation/providers/ground_terrain_test.dart`, `sea_credit_test.dart`, `test/features/lake_map/domain/terrain/sea/sea_terrain_tiles_test.dart`

**Interfaces:**
- Produces:
  - `TerrainTileSource.loading` (`bool get loading => false`): data is on its way that will change tiles. The streamer's `busy` is true while it is.
  - `SeaSquares.loading`, `SeaPatches.loading` (a request is open) and `SeaTerrainTiles.loading` (either).
  - `SeaTerrainTiles({..., void Function(Set<String> sourceIds)? onSources})`: called with the source ids of the grids held whenever they change, and with the empty set on `close`.
  - `seaTerrainOf(..., void Function(Object view, Set<String> sourceIds)? onSources)`: `view` is the tile source reporting.
  - `List<LakeSource> seaCreditOf(Iterable<String> sourceIds)`: one entry a source, in a fixed order (GMRT, EMODnet, ETOPO 2022, NOAA NCEI, swissBATHY3D, then lake pack sources by `LakePackCoverage.sourcesOfGrid`); an id it does not know gets an entry named by `bathymetrySourceDisplayName`.
  - `class GroundTerrain { final TerrainWorld world; final ValueListenable<List<LakeSource>> credit; final LakeWater? water; }`: `water` is the archive a lake view reads, null at sea.
  - `final groundTerrainProvider = FutureProvider.autoDispose.family<GroundTerrain, SceneGround>`.
  - `void retryGroundTerrain(WidgetRef ref, SceneGround ground)` and `void reportGroundStatus(WidgetRef ref, SceneGround ground, GroundTerrain drawn, LakeViewStatus status)`.

- [ ] **Step 1: Write the failing tests**

`sea_terrain_tiles_test.dart`:
1. `'the source ids of the grids held are reported as they come and go'`: the own square (`'test'`) arrives: `{'test'}`; a lattice square with source `'gmrt'` arrives: both; the camera leaves it: `{'test'}`; `close()`: the empty set.
2. `'a source says it is loading while a square or a patch is on its way'`: true from construction, false once the own square has answered, true again while a lattice square or a patch is open.

`sea_credit_test.dart`:
1. `'every bathymetry source has an entry with a licence and a link'`: for `gmrt`, `emodnet`, `etopo2022`, `noaa_dem`, `swissbathy3d`: `attribution == bathymetrySourceDisplayName(id)`, a non-empty licence name through `LakeSourceLicence.parse`, an https `url`.
2. `'the credit is one entry a source, in a fixed order'`: `seaCreditOf({'noaa_dem', 'gmrt', 'gmrt'})` gives GMRT then NOAA.
3. `'an unknown source is still named'`: `seaCreditOf({'future_source'}).single.attribution == 'future_source'`.

`ground_terrain_test.dart`, with a `ProviderContainer`:
1. `'a lake ground resolves to the lake's terrain and credit'`: overrides as the lake tests use (`lakeTileRepositoryProvider`, `offlineLakeCopyProvider`, `lakePackManifestProvider`): `world.id == water.id`, `world.revision == LakePackCoverage.revisionOf(water)`, `credit.value == lakeCreditOf(water, published: manifest, copy: null)`, `water == water`.
2. `'an offline copy of another revision is what a lake ground draws'`: `water` is the copy's, `world.revision` the copy's, the credit the copy's.
3. `'a lake ground whose copy cannot be read draws the published archive'`: `offlineLakeCopyProvider` throws: resolves, with the published water.
4. `'a lake ground without a tile repository is an error'`: `lakeTileRepositoryProvider` throws: the provider is in error.
5. `'a sea ground resolves to the sea terrain, with a credit that follows its views'`: `seaSquareLoaderProvider` and `seaPatchLoaderProvider` overridden with fakes: `world.id == SeaGround(place).id`, `water` null, the credit empty; open two tile sources, answer the own square (`'gmrt'`) in both: the credit is the GMRT entry; close one: unchanged; close both: empty. (Review Focus 5.)
6. `'a sea ground without loaders is an error'`: both providers null: error.
7. `'a failed sea view is reported as a miss, a failed lake view as the lake's'`: `reportGroundStatus` with `failed` and `empty` sets `seaTerrainMissNotifierProvider(id)` to false and true; with a lake ground it sets `lakeTerrainMissNotifierProvider(water.id)` with the drawn archive; `ready` and `starting` set nothing; `unsupported` sets `lakeRendererUnsupportedProvider` for both.

- [ ] **Step 2: Run them to see them fail**

Run: `flutter test test/features/lake_map/presentation/providers/ground_terrain_test.dart test/features/lake_map/presentation/providers/sea_credit_test.dart test/features/lake_map/domain/terrain/sea/sea_terrain_tiles_test.dart`
Expected: FAIL to compile.

- [ ] **Step 3: Implement**

The lake branch of `groundTerrainProvider` does what `SiteLakeScene.build` does today: awaits `lakeTileRepositoryProvider.future`; awaits `offlineLakeCopyProvider(water.id).future` and takes null if that throws; watches `lakePackManifestProvider`; `read = lakeToDraw(water, copy)`; `world = lakeTerrainOf(read, readTile: ..., rejectTile: ...)`; a credit of `lakeCreditOf(water, published: manifest, copy: copy)`. The sea branch reads the two loaders (an error when either is null), keeps the source ids per open view in a map, and sets the credit to `seaCreditOf` of their union. Both dispose their credit notifier with the provider. `retryGroundTerrain` invalidates `lakeTileCacheProvider`, `lakeOfflineStoreProvider` and `lakeTileRepositoryProvider` for a lake, as the scene does today, then the provider itself.

- [ ] **Step 4: Run them to see them pass**

Run: the command of Step 2, plus `test/features/lake_map/presentation/render/terrain_streamer_test.dart`. Expected: all pass, and `wc -l` of the streamer is at most 784.

- [ ] **Step 5: Commit**

```bash
git add lib/features/lake_map test/features/lake_map
git commit -m "feat(lake-map): resolve a pack lake or a place at sea into what a scene draws"
```

---

### Task 3: The scene takes a ground

**Files:**
- Modify: `lib/features/lake_map/presentation/widgets/site_lake_scene.dart`
- Modify: `lib/features/site_scape/presentation/site_lake_pane_body.dart`, `lake_position_pane.dart` (the pane class only)
- Modify: `lib/features/lake_map/presentation/providers/lake_site_providers.dart`, `lake_scene_subject.dart`, `lake_site_retry.dart`
- Modify: `lib/features/site_scape/presentation/site_terrain_pane.dart` (the one call that passes `water`)
- Test: `test/features/lake_map/presentation/site_lake_scene_test.dart`, `test/features/site_scape/presentation/lake_position_pane_test.dart`, `site_terrain_pane_lake_test.dart` (constructors only), `test/features/lake_map/presentation/site_sea_scene_test.dart` (new)

**Interfaces:**
- Consumes: Tasks 1 and 2.
- Produces:
  - `SiteLakeScene({..., required SceneGround ground, void Function(LakeViewStatus status, GroundTerrain drawn)? onStatus})` in place of `water`.
  - `SiteLakePaneBody({..., required SceneGround ground})` and `LakePositionPane({..., required SceneGround ground})` in place of `water`.
  - `LakeSiteOverlay.water` becomes nullable and optional. `lakeSiteOverlayProvider` and `lakePositionOverlayProvider` no longer give null for a place outside every pack lake: their `sites` are then `sitesNearProvider(center)`.
  - `LakeSceneSubject.retry(WidgetRef ref, {String? waterId})`.

- [ ] **Step 1: Write the failing tests**

`site_sea_scene_test.dart` (new), with `withRendererLoading()` and overrides for the loaders, `sitesProvider`, `siteProvider`, `siteFeaturesProvider`:
1. `'a place at sea is drawn by the lake renderer from its sea terrain'`: `SiteLakeScene(ground: SeaGround(place), subject: LakeSiteSubject('s1'), ...)`: one `LakeTerrainView` whose `terrain.id` is the ground's, `terrain.waterLevelM == 0`, `exaggeration == 1.0`, `focus` at the site.
2. `'a rebuild keeps the view'`: pump again with a new `visible` set: `initializeRenderer` was called once and the view's key is unchanged. (Review Focus 4.)
3. `'the credit names the sources its tiles draw'`: status `ready`, then open the terrain's tiles and answer the own square from `'gmrt'`: the attribution shows `GMRT`; tapping it opens the sources sheet with the GMRT entry.
4. `'the diver's other sites nearby are its markers'`: a second site 5 km away is among the view's markers; one 40 km away is not.
5. `'a site's exaggeration override is used at sea as in a lake'`: an override of 3 gives `exaggeration == 3`.
6. `'without loaders the scene says it could not load, and retries'`: loaders null: `LakeMapMessage`; with loaders back and a tap on retry: the view.

`site_lake_scene_test.dart`, `lake_position_pane_test.dart`, `site_terrain_pane_lake_test.dart`: every `water: w` argument of the three widgets becomes `ground: LakeGround(w)`, and an `onStatus` that read `drawn` reads `drawn.water`. No other change: these are the tests that hold the pack lake path to its behaviour.

- [ ] **Step 2: Run them to see them fail**

Run: `flutter test test/features/lake_map/presentation/site_sea_scene_test.dart test/features/lake_map/presentation/site_lake_scene_test.dart test/features/site_scape/presentation/lake_position_pane_test.dart test/features/site_scape/presentation/site_terrain_pane_lake_test.dart`
Expected: FAIL to compile, naming `ground`.

- [ ] **Step 3: Implement**

In `SiteLakeScene.build`: watch `groundTerrainProvider(widget.ground)` where it watched the tile repository; show the error message when it has an error and no value, with `retryGroundTerrain` for it; wait while it has no value; take `terrain` from `world`; pass the resolved `GroundTerrain` to `onStatus`; build the attribution inside a `ValueListenableBuilder` on `credit`. The lines that read the copy, the manifest, `lakeToDraw` and `lakeTerrainOf` go: the provider has them. `SiteLakePaneBody` keys the scene by `ground.id` and reports through `reportGroundStatus`.

- [ ] **Step 4: Run them to see them pass**

Run: the command of Step 2, plus `test/features/lake_map/presentation/lake_map_page_test.dart`. Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add lib/features/lake_map lib/features/site_scape test/features/lake_map test/features/site_scape
git commit -m "refactor(lake-map): the lake scene draws a ground, a pack lake or a place at sea"
```

---

### Task 4: The four choosers

**Files:**
- Modify: `lib/features/site_scape/presentation/site_terrain_pane.dart`, `lake_position_pane.dart` (the page class)
- Modify: `lib/features/dive_3d/presentation/pages/spatial_site_page.dart`, `lib/features/nav_track/presentation/pages/nav_track_seascape_page.dart`
- Test: `test/features/site_scape/presentation/site_terrain_pane_sea_test.dart` (new), `lake_position_pane_test.dart`, `test/features/dive_3d/presentation/pages/spatial_site_page_routing_test.dart`, `test/features/nav_track/presentation/pages/nav_track_seascape_page_routing_test.dart`

**Interfaces:**
- Consumes: `siteSeaGroundProvider`, `seaGroundAtProvider`, `SceneGround` (Task 1); the widgets of Task 3.

- [ ] **Step 1: Write the failing tests**

`site_terrain_pane_sea_test.dart`, on the existing `page(...)` and `readyState()` support, with `noLake`, the flag provider and `siteSeaGroundProvider` overridden:
1. `'with the flag off a sea site keeps its seascape'`: `Dive3dInteractiveViewport`, no `SiteLakeScene`, and `siteSeaGroundProvider` was never read. (Review Focus 1.)
2. `'with the flag on a sea site opens in the lake renderer'`: `SiteLakeScene` whose ground is the `SeaGround`; the dock has the home button; the appearance sheet opens with the slider at 1.0.
3. `'a site in a pack lake still opens on its lake'`: lake overrides and a sea ground both present: the scene's ground is the `LakeGround`.
4. `'a pack lake that failed gives way to the sea terrain, and without one to the seascape'`: report `failed` on the lake view: the scene's ground becomes the `SeaGround`; with `siteSeaGroundProvider` giving null: the seascape. (Review Focus 2.)
5. `'a sea view that fails gives way to the seascape and stays there'`: with the real `siteSeaGroundProvider` and a grid: report `failed` on the view: the seascape, and still the seascape after ten pumps; the network stream then emits `offline` and `unmetered`: the lake renderer again. (Review Focus 3.)
6. `'a device without Flutter GPU keeps the seascape'`: `withoutFlutterGpu()`: after the pumps the seascape, as in the lake test.
7. `'while the question is open the pane waits'`: `siteSeaGroundProvider` pending: a progress indicator, neither view.

`lake_position_pane_test.dart`: `'a position at sea opens in the lake renderer with the flag on, and falls back with it off'`.

`spatial_site_page_routing_test.dart` and `nav_track_seascape_page_routing_test.dart`, one each: `'a dive (a track) at a sea site goes to the pane when the place has a sea ground'`: with a seascape that is not ready, which today would send it to the standalone view.

- [ ] **Step 2: Run them to see them fail**

Run: `flutter test test/features/site_scape/presentation/site_terrain_pane_sea_test.dart test/features/site_scape/presentation/lake_position_pane_test.dart test/features/dive_3d/presentation/pages/spatial_site_page_routing_test.dart test/features/nav_track/presentation/pages/nav_track_seascape_page_routing_test.dart`
Expected: the new tests FAIL on what they find; the existing ones pass.

- [ ] **Step 3: Implement**

Each chooser, inside its existing `offered and not unsupported` block and after its pack lake answer: with no usable lake, watch `siteSeaGroundProvider(siteId)` (or `seaGroundAtProvider(position)`); wait while it has neither value nor error; a ground goes where the lake goes. `SiteTerrainPane` builds one `SiteLakePaneBody` for whichever ground it has, and `_docked` takes `lakeRenderer` as a flag in place of the lake. With the flag off `siteSeaGroundProvider` answers null at once, and the pane must not show a spinner frame for it: read `seaTerrainOfferedProvider` first and skip the watch when it is false.

- [ ] **Step 4: Run them to see them pass**

Run: the command of Step 2, plus `test/features/site_scape/presentation/site_terrain_pane_lake_test.dart test/features/nav_track/presentation/pages/nav_track_seascape_page_lake_test.dart`. Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add lib/features test/features
git commit -m "feat(dive-3d): open sea sites in the lake renderer behind the SEA_TERRAIN flag"
```

---

### Task 5: A pinned depth follows a rebuilt tile

**Files:**
- Modify: `lib/features/lake_map/presentation/render/lake_spot_tracker.dart`
- Test: `test/features/lake_map/presentation/render/lake_spot_tracker_test.dart`

**Interfaces:**
- No new names. `LakeSpotTracker.update` reads the pinned spot again when the terrain under it is drawn at the zoom it was read at and at another height.

- [ ] **Step 1: Write the failing test**

`'a pinned spot follows the terrain when its tile is built again'`: pin a spot read at zoom 15 and height -10; `groundOf` then answers zoom 15 and height -12: after `update` the spot's elevation is -12. Then zoom 13 and height -8 (the camera moved away, a coarser tile stands in): the spot keeps -12.

- [ ] **Step 2: Run it to see it fail**

Run: `flutter test test/features/lake_map/presentation/render/lake_spot_tracker_test.dart`
Expected: FAIL, the spot still reads -10.

- [ ] **Step 3: Implement**

The condition `ground.zoom > _readZoom` gains: or the same zoom and a height that differs from the one last read.

- [ ] **Step 4: Run it to see it pass, then the final checks**

Run: the command of Step 2. Then `dart format .` (0 changed), `flutter analyze` ("No issues found!"), `python3.14 scripts/checks/check_docs_links.py` (ok).

- [ ] **Step 5: Commit**

```bash
git add lib/features/lake_map test/features/lake_map
git commit -m "fix(lake-map): a pinned depth follows a terrain tile that is built again"
```

---

## After the review

One fresh review of the whole slice found nothing critical. It compared the
moved pack lake logic with the old scene line by line and found it
equivalent, and traced a build with the flag off as reading no sea provider
at all. Its one important finding and its minor ones were fixed in one commit
after Task 5, except three it named as matters for later, listed last.

Departures from this plan:

- **The resolver is not a future.** `groundTerrainProvider` is a plain
  provider of an `AsyncValue`, combined from what it waits for as that
  stands. As a future the view came a frame later than today and blanked for
  a frame when a lake's archive changed, which the pack lake tests caught.
- **The camera has a ceiling at sea, so camera code did change.** The plan
  gave a sea terrain a box 30 km around the place and no more. With that
  box alone the chart could zoom out to 99 km (198 km on an upright phone)
  over some 30 km of loaded terrain. `TerrainWorld.ceilingM` is 15 km at
  sea, the least a lake camera has, and `lakeStartCamera`, `refitLakeStart`
  and `lakeChartCamera` take it as an optional `ceiling`. A lake gives none.
  The room is 30 km north, east and west and about 50 km south, where the
  start pose of a box stands.
- **The sea credit is written a moment after the grids change**, not in the
  same call. A view closes its tiles from its own dispose, while the widget
  tree is locked, and a second scene of the same place may be showing that
  credit: written at once, the framework refused it.
- **Loading is shown, not drawn.** The tile activity mark follows the
  terrain's own loading, but that is no reason for the view to draw every
  frame while a slow service answers. An answer wakes the view when it
  brings a grid or ends what the mark shows (see the code review below).
- **A retry finds the lake itself.** `LakeSceneSubject.retry` takes no lake
  id: the overlay lists the sites of the lake its place lies in, whatever
  the scene stands on, and that is the lake a retry reloads.
- **The credit entries name who holds each source**, as the app's licence
  page does; a lake pack grid read from an outdated offline copy is
  credited from the entry kept with it; a source without an entry is named
  once and the sources sheet offers no dataset link for it. A test reads
  the source ids from the bathymetry sources' own files, so a new source
  cannot be drawn without an entry.
- **Sites near a place count across the antimeridian.**
- Three existing tests changed meaning by design: an overlay outside a pack
  lake now exists, with the diver's sites nearby, and the test that a new
  description keeps the view now has the lake resolved anew to get one.

Rulings on what the reviewer set aside, none of which changes this slice:
the position pane against the standalone views for dives and tracks at sea,
a few hundred site markers within reach, map imagery requests along a
coast, and a device known to lack Flutter GPU trying once a session are all
questions for the slice that turns the default on; the behaviours of slices
2 and 4 now on screen were reviewed there.

Carried into slice 6, before the default turns on:

- **The order of choice is written in four places**, in two spellings of
  "settled". One provider for a site and one for a position would hold it
  in one. It rewrites code the open pull request chain owns, so it waits
  for that chain to land.
- **A view opened without a focus** would start above the ceiling at sea.
  Every host passes one today.
- What only a running renderer shows: the depth ramp, legend and contours
  at sea, the camera's room and ceiling in the hand, tile cuts on a phone,
  and the screenshots a pull request for this slice needs.

## After the code review

A second review, of the pull request's own commits, found seven things,
all fixed in one commit. The two about where the renderer cannot draw are
one entry here:

- **A retry is silent.** The first review's fix had every answer wake the
  view, a failed retry included, so a view that was offline drew for two
  seconds after each of up to sixteen retries a minute. `loading` now
  counts first requests only, and an answer is news when a grid came, for
  the place's own square, or when the last first request has ended.
- **No sea terrain where the renderer cannot draw.** Its tiles and flat
  frame end at the antimeridian and Web Mercator ends short of the poles.
  `seaTerrainReaches` keeps a place whose camera room crosses 180 degrees,
  or leaves the 84 degrees the depth lattice covers, on its seascape.
- **The credit follows what arrives late.** A lake pack grid drawn before
  the coverage is read, or read from an offline copy whose entry is still
  loading, is credited again when either arrives.
- **One credit an id.** Two sources that share a dataset name are two
  entries.
- **A message of its own.** A sea scene that cannot load says that the
  terrain could not be loaded (`lakeMap_error_loadTerrain`, in every
  language), no longer that a lake could not.
- **The first report counts.** A view reports its camera only once the
  diver has steered, so the patches no longer set the first report aside:
  one step of the wheel is one report.

A review left on the pull request named three things. Two are among the
seven above (the antimeridian, kept as a guard and not drawn across, and
the first camera report). The third changes a choice of slice 2:

- **A remembered fallback gives way to better data.** The loader kept a
  provisional grid for the session, so that a struggling source is not
  resolved again for every view. It still does, but a grid held now comes
  before it, and once the cache holds a row for the square the fallback is
  let go and the square is read from the cache. A view opened after a
  reload that reached the better source draws that source's depths, under
  its own credit.
- **A first move counts from where the view opens.** The squares took
  their first report as where the view stood. They are now told where it
  opens looking, its place, so one step that carries the camera far brings
  the squares around the new point.

## After the second code review

A second pass over the pull request, once it stood on `main` alone, found
four more things, fixed in one commit:

- **Clearing the map data reaches the sea loader.** Its remembered
  fallbacks outlived a cleared cache, whose rows were what told it there
  was better. The clear now counts a generation of the cache
  (`bathymetryCacheGenerationProvider`), the loader lets go of everything
  when that has moved on, and a grid that is being read again is not taken
  as held.
- **One terrain is one ground.** Two sea grounds with one id were not
  equal, so a place that moved by a few centimetres resolved a second
  terrain while the running view kept reporting to the first: the credit
  went blank. A sea ground is now equal by its id.
- **The next wider patch.** A stage that came to nothing leaves the next
  wider one that fits to try, once, so a diver who goes straight in close
  is not left without any patch where the seascape shows the wider one.
- **A wider margin at the antimeridian.** The guard counted the camera's
  room alone. The point looked at lies up to 6 km beyond it and the
  lattice is searched 0.3 degrees around that, so the margin is now about
  70 km on the ground.

A view also closes the tiles of a start that did not finish.
