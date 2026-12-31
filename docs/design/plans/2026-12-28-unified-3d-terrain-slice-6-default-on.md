# Unified 3D Terrain, Slice 6: Sea Terrain On by Default Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Every build draws a place with depth data in the lake renderer unless it is told not to, the four hosts ask one provider what a place stands on, and the user documentation says what a diver now sees at sea.

**Architecture:** `seaTerrainFlag` becomes a switch that is on unless a build turns it off, as `lakeMapFlag` is. The order "pack lake, then sea terrain, then what the place shows today" moves out of the four hosts into two providers beside `SceneGround`, one for a site and one for a bare position. Nothing in the terrain, the renderer or the loaders changes.

**Tech Stack:** Flutter, Dart, Riverpod, flutter_test.

**Spec:** `docs/design/specs/2026-12-27-unified-3d-terrain-view-design.md`, Delivery, slice 6. Slice 5 and both of its review rounds are recorded in `docs/design/plans/2026-12-28-unified-3d-terrain-slice-5-sea-sites.md`.

## Global Constraints

- Starting state is the tip of pull request #6237 (`b57ddaa33e0`), which is not on `main` yet. This slice is a pull request of its own, based on `main` and carrying #6237's commits until that one lands.
- A build can still leave sea terrain out: `--dart-define=SEA_TERRAIN=false`. With it off, no host asks whether a place has a sea terrain, as before.
- A pack lake behaves as it does today. Where the lake renderer cannot run, or a place has no sea terrain, the place keeps what it shows today.
- Each host keeps the gate it has: the three site hosts ask only where the build offers the lake map and the device has not failed to draw it; the page for a bare position asks only where the lake map is usable.
- No new strings. Units, colours and spacing are untouched.
- User documentation lives in `docs/user/`; `scripts/checks/check_docs_links.py` must pass.

## Review Focus

- A host that showed a spinner for one more frame, or one frame less, than before the order moved into a provider: a pack lake site must still open without building the seascape first.
- A test elsewhere in the suite that pumps a site, dive or track page a fixed number of times and now meets the sea branch first: with the default on, every such page asks for the site's depth square before it falls back.
- A build with `SEA_TERRAIN=false`: the providers must return "nothing" without reading the site, the lake or the depth grid for the sea.
- A lake whose terrain could not be loaded, at a place with a sea terrain: the sea terrain, not the seascape.
- A reload of the site or of the lake coverage under an open view: the ground kept through the reload, not a flash of the spinner.

---

### Task 1: The order of choice in one place

**Files:**
- Create: `lib/features/lake_map/presentation/providers/scene_ground_choice.dart`
- Test: `test/features/lake_map/presentation/providers/scene_ground_choice_test.dart`
- Modify: `lib/features/site_scape/presentation/site_terrain_pane.dart`, `lib/features/site_scape/presentation/lake_position_pane.dart`, `lib/features/dive_3d/presentation/pages/spatial_site_page.dart`, `lib/features/nav_track/presentation/pages/nav_track_seascape_page.dart`

**Interfaces:**
- Consumes: `siteLakeProvider`, `positionLakeProvider`, `lakeTerrainUnavailableProvider`, `lakeMapOfferedProvider`, `lakeRendererUnsupportedProvider`, `seaTerrainOfferedProvider`, `siteSeaGroundProvider`, `seaGroundAtProvider`, `LakeGround`, `SeaGround`.
- Produces:
  - `siteSceneGroundProvider`: `Provider.autoDispose.family<AsyncValue<SceneGround?>, String>` keyed by site id. Data null where the build offers no lake map, where the device failed to draw it, and where the site has neither ground. Loading while the site's lake, and then its sea ground, are not known. Never an error.
  - `positionSceneGroundProvider`: the same for a `GeoPoint`, without the gate: its one host asks only where the lake map is usable.

Not futures, for the reason `groundTerrainProvider` is none: a host has its answer in the frame the last part arrives.

- [ ] **Step 1: Write the failing tests**

In `scene_ground_choice_test.dart`, with `siteLakeProvider`, `positionLakeProvider`, `siteSeaGroundProvider` and `seaGroundAtProvider` overridden and their reads counted:

1. `'a site in a pack lake stands on the lake, and the sea is not asked'`.
2. `'a lake whose terrain could not be loaded gives way to the sea terrain'`: report a miss through `lakeTerrainMissNotifierProvider`; data is the `SeaGround`.
3. `'a site outside every pack lake stands on its sea terrain'`, and `'...on nothing where it has none'`.
4. `'with sea terrain off, a site outside every lake stands on nothing, and the sea is not asked'`.
5. `'where the build has no lake map, or the device cannot draw it, nothing is asked at all'`: both gates, zero reads.
6. `'loading while the lake is not known, then while the sea ground is not known'`: completers; `hasValue` false in both.
7. `'a ground is kept while its lake is read again'`: invalidate the lake provider with a pending second answer; data stays the `LakeGround`.
8. `'a position asks the same, in the same order'`: cases 1 to 4 for `positionSceneGroundProvider`.

- [ ] **Step 2: Run them and see them fail**

Run: `flutter test test/features/lake_map/presentation/providers/scene_ground_choice_test.dart`
Expected: does not compile, `siteSceneGroundProvider` is not defined.

- [ ] **Step 3: Write the two providers**

One private function does the order for both, given the lake's `AsyncValue`, and a function that watches the sea ground only when it is needed.

- [ ] **Step 4: Run the tests**

Expected: PASS.

- [ ] **Step 5: Have the four hosts ask the provider**

Each host replaces its own lake and sea reads with one watch. `SiteTerrainPane`, `_DiveAtSite` and `NavTrackSeascapePage` watch `siteSceneGroundProvider`; `LakePositionPage` keeps its `lakeMapUsableProvider` and position checks and watches `positionSceneGroundProvider`. Their spinners, fallbacks and comments stay.

- [ ] **Step 6: Run the hosts' tests**

Run: `flutter test test/features/site_scape/presentation/site_terrain_pane_sea_test.dart test/features/site_scape/presentation/site_terrain_pane_lake_test.dart test/features/site_scape/presentation/lake_position_pane_test.dart test/features/dive_3d/presentation/pages/spatial_site_page_routing_test.dart test/features/nav_track/presentation/pages/nav_track_seascape_page_routing_test.dart test/features/nav_track/presentation/pages/nav_track_seascape_page_lake_test.dart`
Expected: PASS, unchanged.

- [ ] **Step 7: Commit**

`refactor(lake-map): one provider says what a site or a position stands on`

### Task 2: On unless a build turns it off

**Files:**
- Modify: `lib/features/lake_map/presentation/providers/sea_terrain_providers.dart`
- Test: `test/features/lake_map/presentation/providers/sea_terrain_providers_test.dart`

- [ ] **Step 1: Change the test that pins the default**

`'the flag is on unless the build turns it off, and needs the lake renderer'`: `seaTerrainFlag` is true; `seaTerrainOfferedProvider` is true in a plain container and false with `lakeMapOfferedProvider` overridden to false.

- [ ] **Step 2: Run it and see it fail**

Expected: FAIL, `Expected: true, Actual: <false>`.

- [ ] **Step 3: `bool.fromEnvironment('SEA_TERRAIN', defaultValue: true)`**, with the doc comment saying how a build leaves it out.

- [ ] **Step 4: Run the provider tests and the hosts' tests of Task 1**

Expected: PASS. A host test that relied on the old default is given `seaTerrainOfferedProvider.overrideWithValue(false)` only if what it tests is the seascape itself; otherwise it is given what the sea branch reads.

- [ ] **Step 5: Commit**

`feat(dive-3d): draw sea sites with the lake renderer by default`

### Task 3: The user documentation

**Files:**
- Modify: `docs/user/dive-sites.md`

- [ ] **Step 1:** A section "3D terrain at sea" after "Lake map": which places open in the lake renderer, what loads as the diver flies (the square around the place, its neighbours, sharper detail close to the place where a finer survey exists), the 30 km of room and the true vertical scale with the slider that raises it, the credit, what works offline, and which places keep the simpler 3D seascape (no depth data, a device that cannot draw it, the web, a place within about 70 km of the 180 degree meridian or beyond 84 degrees of latitude, terrain that would not load).
- [ ] **Step 2:** Bring the sentences of "3D seascape overlays" and "Lake map" that say "at sea" or name only lakes in line with it.
- [ ] **Step 3:** Run `python3.14 scripts/checks/check_docs_links.py`. Expected: `User docs rules: ok`.
- [ ] **Step 4: Commit** `docs(user): 3D terrain at sea`

### Task 4: Checks

- [ ] `dart format .` changes nothing; `flutter analyze` reports no issues.
- [ ] The pre-push hook runs the affected tests. A test elsewhere that now meets the sea branch is fixed as Task 2, Step 4 says.

---

## After the review

One fresh review of the whole slice read the old hosts against the new, hunk by hunk, and found the move into a provider behaviour-preserving: same gates, same spinner, same fallback, no frame gained or lost. What it found lay in what a default of "on" exposes. All of it is fixed in one commit after Task 3.

Departures from this plan:

- **Sea terrain is offered only where the device is known to draw the lake renderer.** The plan had `seaTerrainOfferedProvider` true in a plain container. Flipping the default alone sent every device without Flutter GPU through a view that starts only to fail, once a session, and ten seascape tests failed for the same reason: a test run is such a device. `seaTerrainOfferedProvider` now also reads `lakeRendererAvailableProvider`, the probe the lake map's own entries use, and those tests pass untouched. The site hosts' gate for a pack lake is as it was.
- **So the suite would have kept running the old default.** Each host has at least one test that leaves the switch real and only says the device can draw, and the pane models a device without Flutter GPU as one where the probe says no.
- **A view that could not start is no longer the end of the lake renderer for the session, unless the device has no Flutter GPU.** `reportGroundStatus` set the session flag on any failed start. With every site with depth data now able to trip it, that would hide the lakes on the map and in the catalogue too. It is this ground's miss, as on the lake map's own page.
- **The lake pack's note shows while the pane waits to learn what a site stands on.** The sea terrain waits for the site's depth grid as the seascape does, and on a first start the pack loads beside it.
- **The user documentation does not promise that a downloaded region opens a site that was never opened.** A region keeps the map's lattice squares, and a site's own square is another one.

Rulings on what the reviewer could not judge:

- A vertical exaggeration saved for a site under the older seascape now applies to the true-scale view. It is the diver's own setting for that site and one slider away; left as it is.
- Whether the probe passes on Android, Windows and Linux is not known from here. Where it says no, the place keeps its seascape, which is the safe side.
- The README still shows the older seascape for a sea site. It takes a picture from a real build, with the screenshots of this pull request.

## After the first look at a real build

The screenshots for the pull request were the first time the sea view was seen running from this branch, and the street map on the land was soft: at the place a view opens on, one map pixel covered about 57 screen pixels.

The cause is a rule of slice 5 meeting how the map is drawn. A terrain tile drapes the map tile with its own address, so the map is as sharp as the terrain is finely split. `SeaTerrainTiles.finerThan` stops a sea tile from splitting where the depth data has nothing finer than its mesh, which over a 115 m source is every tile at the root zoom, 4.6 km wide with a map pixel of 18 m. A lake never met this, because a lake's tiles split wherever the camera is close.

- **A tile with nothing finer in its terrain is still split for its map picture.** `TerrainLodSelector.select` takes `drapes` beside `refines`. Such a tile is split once its picture is drawn `kMapPictureStretch` (2) times its size, down to the map's finest zoom or the terrain's, whichever comes first. The view passes `drapes` only while it draws the map.
- **No more depth data is asked for.** A sea tile is cut from the grids already held, at whatever zoom is asked. What it costs is map tiles and a place in the tile budget: about 410 tiles around a camera near the ground in a view 1,300 pixels high, against 1,650 at a stretch of 1.
- **A tile split for the shape of its ground is split as before**, so a lake is drawn as it was.

Not changed: a view opens 160 m above the water and 320 m south of the site, as a lake site's does. On a coast that faces north that is over the land.

## After the pull request review

Two findings on what a cleared or reloaded bathymetry cache leaves behind, both fixed:

- **A view open across the clear kept its old grids.** A sea view holds the grids it opened with for as long as it lives, and the terrain's key did not change. The count of cache clears is now part of a sea terrain's revision, and `groundTerrainProvider` watches it: a scene still mounted starts a view anew, as it does for a lake whose archive changed.
- **A request the clear overtook put a fallback grid back.** Asked before the clear and answered after it, it stored its grid in the loader's memory that another request had just emptied. The loader now checks the count again after its reads and, when it has moved, reads again.
