# Unified 3D Terrain, Slice 4: Sharper Terrain Near the Site Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A sea terrain draws the sharper depth patches the seascape loads around a site today: one stage at a time, once the diver has flown close, and only where the place's own square comes from a source with finer data. No screen uses a sea terrain yet.

**Architecture:** A patch is a third kind of `SeaGrid`, preferred over the place's own square, with a level per stage so a finer patch wins inside a coarser one. A small loader, `SeaPatches`, asks for the stage that fits how close the camera is. The tile source tells the selector, tile by tile, whether finer tiles would show more than this one, so detail goes only where a grid has it.

**Tech Stack:** Flutter, Dart, flutter_test, fake_async, clock.

**Spec:** `docs/design/specs/2026-12-27-unified-3d-terrain-view-design.md`, section "6. Sharper terrain near the site" and the order of preference in section 2. Slice 4 of the Delivery section. Slice 3 is not built here: pull request #6223 delivers it.

## Global Constraints

- Starting state is this branch after slice 2 (commit `8a3adf00734`). The branch still sits on an older tip of the #6217 chain; it moves before slice 5. This slice therefore stays in files only this branch has, apart from `terrain_streamer.dart`, `terrain_lod_selector.dart` and `terrain_tile_source.dart`, where it adds a few lines to code slices 1 and 2 wrote.
- Nothing a diver can see or measure changes. A pack lake behaves as before: the selector's new question has a default that changes nothing.
- Opening asks for no patch. A patch is asked for only after the diver has steered and the camera has rested for `kDepthSettleDelay`, one request at a time.
- A patch is asked for only where the place's own square came from the NOAA coastal DEM or swissBATHY3D, through the same `getGridForSpan` call and cache row as the seascape (the place's exact coordinate, the stage's span and cell cap).
- A patch that is not finer than the own square is not drawn. Nothing is invented: a patch's holes show the own square, or nothing.
- A patch request without a definite answer is asked again after 1 s, doubling to 60 s. A patch that came back no finer, or that the cache says is not there, is not asked for again by that view.
- Domain files under `lib/features/lake_map/domain/` import no Flutter and nothing from `presentation/`.
- Files stay under 800 lines. `terrain_streamer.dart` is 773: this slice may add at most 10.
- No em dashes or en dashes as prose punctuation anywhere. No mention of any AI tool in commits, PR text or code.
- Run only the test files this plan names, by path, at most 15 in one run. `dart format .` and `flutter analyze` before each commit.

## Decisions this plan makes

| Question | Chosen | Why |
| --- | --- | --- |
| How close is close | A stage is asked for when the camera is within the stage's span of the point it looks at, and that point lies within half the span of the place | The patch then about fills the view, and lies under what the diver looks at. |
| Which stage | The finest one that fits, alone | "One stage at a time", and a diver who opens close to a site wants the 1 km patch, not three requests on the way to it. |
| Patches held | Every stage loaded stays for the life of the view; a finer one wins inside a coarser one | At most three grids, and flying out and back asks for nothing again. |
| Fade at a patch's edge | An eighth of its shorter side, at most the 1000 m of a square | A 1 km patch faded over 1000 m would never show more than half of itself. |
| Finest zoom | Five levels below the roots as a ceiling; below the first level a tile is split only where a held grid has cells finer than the tile's mesh | The spec's zoom 16 plus the pack's two virtual levels. A site on coarse data loads none of it. |
| A terrain's name | `id` names the exact place, not its cache cell | Two sites in one cell share a square but not a patch. |

## Review Focus

1. A source is down and a lesser one answers the patch request. The coarse patch must not cover the finer own square, and the request must not repeat on a timer (each repeat runs the whole source chain).
2. A view opens close to its site. No patch may be asked for until the diver has steered.
3. A 1 km patch inside a 4 km patch inside the own square. The finest measured value wins at the centre, and each gives way to the next at its edge without a step.
4. A site whose square comes from a coarse source. No tile below the first level is ever wanted, however close the camera.
5. A patch arrives while its tiles are on screen. They are cut again and finer tiles become wanted, through the mechanism slice 2 built.

---

### Task 1: Patches among the grids

**Files:**
- Modify: `lib/features/lake_map/domain/terrain/sea/sea_grid.dart`, `sea_tile.dart`
- Test: `test/features/lake_map/domain/terrain/sea/sea_grid_test.dart`, `sea_tile_test.dart`

**Interfaces:**
- Produces:
  - `enum SeaGridKind { lattice, place, patch }`.
  - `SeaGrid(BathymetryGrid grid, this.kind, {this.level = 0})`; `int get rank` (`kind.index * 8 + level`: grids of a higher rank are preferred); `double get cellMeters` (the smaller of its cell's two sides on the ground); `double get shortSideMeters` (of its footprint); `int get finestZoom`.
  - `const int kSeaMeshQuads = 64;` and `int seaZoomForCells(double cellMeters, double latitude)`: the coarsest zoom at which a mesh cell (a tile edge over `kSeaMeshQuads`) is no larger than `cellMeters`.
  - `seaDepthAt` and `seaTileFrom` treat grids by `rank`, in any order given. A patch's fade is `min(blendMeters, shortSideMeters / 8)`.

- [ ] **Step 1: Write the failing tests**

`sea_grid_test.dart`:

```dart
test('a grid knows how fine its cells are and the zoom that shows them', () {
  // 0.001 degrees: 111 m north to south, 110 m east to west at 10 degrees.
  final g = SeaGrid(grid(south: 10, west: 20, depth: (_, _) => 1), SeaGridKind.place);
  expect(g.cellMeters, closeTo(0.001 * 111320 * cos(10.02 * pi / 180), 0.5));
  expect(g.shortSideMeters, closeTo(0.04 * 111320 * cos(10.02 * pi / 180), 5));
  expect(g.finestZoom, seaZoomForCells(g.cellMeters, 10.02));
});

test('finer cells need a finer zoom, and a mesh cell there is no larger', () {
  expect(seaZoomForCells(66.7, 0), 14);
  expect(seaZoomForCells(66.7, 60), 13);
  expect(seaZoomForCells(1.67, 0), 19);
  for (final cell in [1.67, 3.0, 33.3, 50.0, 66.7]) {
    for (final lat in [0.0, 45.0, 70.0]) {
      final z = seaZoomForCells(cell, lat);
      final mesh = 2 * kOrigin * cos(lat * pi / 180) / (1 << z) / kSeaMeshQuads;
      expect(mesh, lessThanOrEqualTo(cell));
      expect(mesh * 2, greaterThan(cell));
    }
  }
});

test('a patch ranks above the own square, a finer patch above a coarser', () {
  SeaGrid of(SeaGridKind kind, [int level = 0]) =>
      SeaGrid(grid(south: 10, west: 20, depth: (_, _) => 1), kind, level: level);
  final ranks = [
    of(SeaGridKind.lattice).rank,
    of(SeaGridKind.place).rank,
    of(SeaGridKind.patch).rank,
    of(SeaGridKind.patch, 1).rank,
    of(SeaGridKind.patch, 2).rank,
  ];
  expect(ranks, [...ranks]..sort());
  expect(ranks.toSet().length, 5);
});
```

`sea_tile_test.dart`, group `seaDepthAt`:

```dart
test('a patch within a patch within the own square: the finest wins, each gives way at its edge', () {
  // Own square 0.08 degrees a side (8.9 km), depth 30. A patch 0.036
  // degrees a side (4 km), depth 20. A patch 0.009 degrees a side (1 km),
  // depth 10. All centred on 10.04, 20.04.
  SeaGrid centred(double side, double depth, SeaGridKind kind, [int level = 0]) {
    final cells = (side / 0.0005).round();
    return SeaGrid(
      grid(south: 10.04 - side / 2 + 0.00025, west: 20.04 - side / 2 + 0.00025,
          rows: cells, cols: cells, cell: 0.0005, depth: (_, _) => depth),
      kind,
      level: level,
    );
  }
  final own = centred(0.08, 30, SeaGridKind.place);
  final wide = centred(0.036, 20, SeaGridKind.patch);
  final fine = centred(0.009, 10, SeaGridKind.patch, 1);
  for (final grids in [[own, wide, fine], [fine, own, wide]]) {
    double at(double lat) => seaDepthAt(grids, lat, 20.04);
    expect(at(10.04), 10, reason: 'the centre of the 1 km patch');
    // A 1 km patch fades over an eighth of its side: 125 m.
    expect(at(10.04 + 0.0045 - 0.0001), closeTo(20, 1.0), reason: 'at its edge');
    expect(at(10.04 + 0.0045 + 0.0005), 20, reason: 'just outside it');
    expect(at(10.04 + 0.018 - 0.0001), closeTo(30, 1.0), reason: 'the 4 km patch\'s edge');
    expect(at(10.04 + 0.03), 30, reason: 'the own square alone');
    final ramp = [for (var i = 0; i <= 40; i++) at(10.04 + i * 0.0005)];
    for (var i = 1; i < ramp.length; i++) {
      expect(ramp[i], greaterThanOrEqualTo(ramp[i - 1] - 1e-9));
      expect(ramp[i] - ramp[i - 1], lessThan(6), reason: 'no step');
    }
  }
});

test('where a patch has a hole the own square shows', () {
  final own = SeaGrid(grid(south: 10, west: 20, depth: (_, _) => 30), SeaGridKind.place);
  final patch = SeaGrid(
    grid(south: 10.01, west: 20.01, rows: 20, cols: 20,
        depth: (r, c) => r == 10 && c == 10 ? null : 10),
    SeaGridKind.patch,
  );
  expect(seaDepthAt([own, patch], 10.02, 20.02), 30);
  expect(seaDepthAt([own, patch], 10.02, 20.025), closeTo(10, 0.01));
});
```

- [ ] **Step 2: Run them to see them fail**

Run: `flutter test test/features/lake_map/domain/terrain/sea/sea_grid_test.dart test/features/lake_map/domain/terrain/sea/sea_tile_test.dart`
Expected: FAIL to compile, naming `patch`, `level`, `rank`, `cellMeters`, `seaZoomForCells`.

- [ ] **Step 3: Implement**

`seaZoomForCells` is `ceil(log2(2 * kOrigin * cos(latitude) / (kSeaMeshQuads * cellMeters)))`, at least 0. `finestZoom` is taken at the middle latitude of the footprint. `seaDepthAt` sorts a copy of the grids by `rank` and walks runs of equal rank as slice 2 walked kinds; `seaTileFrom` sorts once for the whole tile and calls a private variant that takes them sorted.

- [ ] **Step 4: Run them to see them pass**

Run: the command of Step 2.
Expected: all pass, slice 2's tests included.

- [ ] **Step 5: Commit**

```bash
git add lib/features/lake_map/domain/terrain/sea test/features/lake_map/domain/terrain/sea
git commit -m "feat(lake-map): rank sharper patches above the own depth square"
```

---

### Task 2: Patches that load when the camera is close

**Files:**
- Create: `lib/features/lake_map/domain/terrain/sea/sea_patches.dart`
- Test: `test/features/lake_map/domain/terrain/sea/sea_patches_test.dart`

**Interfaces:**
- Consumes: `SeaGrid`, `SeaGridKind.patch` (Task 1); `SeaCell`, `SeaSquareAnswer` (slice 2).
- Produces:
  - `class SeaPatchStage { const SeaPatchStage({required this.spanMeters, required this.maxCells}); }`, with value equality.
  - `typedef SeaPatchLoader = Future<SeaSquareAnswer> Function(SeaPatchStage stage);`
  - `class SeaPatches`:
    - `SeaPatches({required SeaCell place, required List<SeaPatchStage> stages, required SeaPatchLoader load, required Duration settle, required SeaGrid? Function() ownGrid, void Function()? onChanged})`. `stages` runs from the widest to the narrowest. `ownGrid` gives the place's own grid when it is held and comes from a source patches sharpen, else null.
    - `List<SeaGrid> get held` (widest first, kind `patch`, level the stage's index); `void lookAt({required double latitude, required double longitude, required double rangeMeters})`; `List<LakeBbox> takeChanged()`; `void close()`.

**Test fixture** (in the test file): `place = (lat: 10.02, lon: 20.02)`; stages `wide = SeaPatchStage(spanMeters: 6000, maxCells: 120)`, `mid` (4000, 120), `fine` (1000, 600); a `FakePatches` like slice 2's `FakeSquares` keyed by stage; `own` a `SeaGrid` of 0.001 degree cells (111 m) around the place; `patchOf(stage)` a `BathymetryGrid` centred on the place whose cells are `stage.spanMeters / 100` metres; `coarse(stage)` one with 200 m cells. `look(p, {north = 0, range})` calls `lookAt` at the place moved `north` metres.

- [ ] **Step 1: Write the failing tests**

Each inside `fakeAsync`, ending with `close()`:

1. `'nothing is asked for before the diver has steered and rested'`: construction, elapse 1 minute: nothing asked. One `look(range: 300)`, elapse 1 minute: nothing asked (the first report only says where the view stood). (Review Focus 2.)
2. `'close to the place, the finest patch that fits is asked for, alone'`: two looks at range 300, elapse 249 ms: nothing; 1 ms more: `asked == [fine]`. Answer with `patchOf(fine)`: `held.single.kind == patch`, `held.single.level == 2`, `takeChanged()` holds its footprint, `onChanged` called once. Elapse 1 minute: still only `fine` asked.
3. `'further out, the wider stage is asked for and both are held'`: after test 2, looks at range 3500: `asked.last == mid`; answer: `held.map((g) => g.level) == [1, 2]`. Looks at range 5500: `wide`. Looks at range 7000: nothing more.
4. `'a patch is asked for only where the camera looks near the place'`: range 300 but looking 700 m north: `fine` is not asked (beyond half its span), `mid` is not either (range fits `mid`, and 700 m lies within its half span, so `mid` IS asked): assert `asked == [mid]`. Looking 3500 m north at range 300: nothing asked.
5. `'no patch while the own square is not from a finer source'`: `ownGrid` returns null: looks at range 300, elapse 1 minute: nothing asked. Then it returns `own`, another look and rest: `fine` asked.
6. `'a patch no finer than the own square is not drawn and not asked for again'`: answer `fine` with `SeaSquareAnswer(coarse(fine), settled: false)`: `held` is empty, `takeChanged()` is empty; elapse 5 minutes with further looks at range 300: `fine` asked once. (Review Focus 1.)
7. `'a patch the cache says is not there is not asked for again'`: answer `SeaSquareAnswer(null, settled: true)`: as test 6.
8. `'a request without an answer is tried again after 1, 2, 4 ... 60 seconds'`: answer `SeaSquareAnswer(null, settled: false)` each time: the waits between an answer and the next request are `[1, 2, 4, 8, 16, 32, 60, 60]` seconds, with no further look needed.
9. `'one request at a time'`: looks at range 300 (asks `fine`), then at range 3500 while it is open: `mid` is not asked until `fine` has answered, then it is.
10. `'a camera still moving waits, and a look point that is no number is passed over'`: looks every 200 ms for a second: nothing asked; a NaN latitude or range: nothing asked and no timer left.
11. `'a closed view asks for nothing and takes no late answer'`: close with a request open and a settle timer waiting; answer; elapse 5 minutes: `held` empty, `onChanged` not called, nothing more asked, `async.pendingTimers` empty.

- [ ] **Step 2: Run them to see them fail**

Run: `flutter test test/features/lake_map/domain/terrain/sea/sea_patches_test.dart`
Expected: FAIL to compile, `sea_patches.dart` does not exist.

- [ ] **Step 3: Implement `SeaPatches`**

State: the grid held per stage, the stages done with (no gain, or not there), failures per stage (count and `retryAt` from `clock.now()`), the stage in flight, the settle and retry timers, the pending changed boxes, whether a first report was seen, and the last look. On settle and on retry: with the own grid present, take the last stage (the narrowest) for which `rangeMeters <= spanMeters` and the look point lies within `spanMeters / 2` of the place; skip it if held, done with or in flight, or if any request is open; if it failed and is not due, set the retry timer; else ask. An answer: a grid whose `cellMeters` is smaller than the own grid's is held and reported; any other grid, and no grid when settled, marks the stage done with; no grid and not settled counts a failure. After an answer the last look is weighed again, so a stage that became due while another loaded is asked for.

- [ ] **Step 4: Run them to see them pass**

Run: the command of Step 2.
Expected: 11 tests pass.

- [ ] **Step 5: Commit**

```bash
git add lib/features/lake_map/domain/terrain/sea test/features/lake_map/domain/terrain/sea
git commit -m "feat(lake-map): ask for a sharper depth patch once the camera is close"
```

---

### Task 3: Detail only where a grid has it

**Files:**
- Modify: `lib/features/lake_map/domain/terrain/terrain_tile_source.dart`, `terrain_lod_selector.dart`, `look_point.dart`
- Modify: `lib/features/lake_map/presentation/render/terrain_streamer.dart`
- Test: `test/features/lake_map/domain/terrain/terrain_lod_selector_test.dart`, `look_point_test.dart`, `test/features/lake_map/presentation/render/lake_terrain_world_test.dart`

**Interfaces:**
- Produces:
  - `TerrainTileSource.finerThan(TileId id) => true`: whether tiles finer than `id` would show more than it does.
  - `TerrainTileSource.lookAt({required double latitude, required double longitude, required double rangeMeters})`: `rangeMeters` is how far the camera is from the point it looks at.
  - `TerrainLodSelector.select(..., bool Function(TileId id)? refines)`: a tile `refines` answers false for is never split. Null changes nothing.
  - `waterLookPoint` returns `({double x, double z, double range})`.

- [ ] **Step 1: Write the failing tests**

```dart
// terrain_lod_selector_test.dart
test('a tile that would show no more when split is not split', () {
  final s = selector();
  final root = s.roots.first;
  const eye = Vec3(0, 200, 0);
  final open = s.select(eye: eye, viewportHeight: 1000, fovY: 1.0, stateOf: (_) => TileState.loaded);
  expect(open.load.any((t) => t.z > root.z + 1), isTrue);
  final held = s.select(
    eye: eye,
    viewportHeight: 1000,
    fovY: 1.0,
    stateOf: (_) => TileState.loaded,
    refines: (id) => id.z < root.z + 1,
  );
  expect(held.load.every((t) => t.z <= root.z + 1), isTrue);
  expect(held.load.any((t) => t.z == root.z + 1), isTrue);
  expect(held.render, isNotEmpty);
});

// look_point_test.dart: the existing tests read .x and .z; add
test('the range is how far the camera is from the point it looks at', () {
  expect(waterLookPoint(const Vec3(10, 300, 20), const Vec3(0, -3, 4)).range, closeTo(500, 1e-9));
  expect(waterLookPoint(const Vec3(0, 100, 0), const Vec3(1, -0.001, 0)).range,
      closeTo(sqrt(6000 * 6000 + 100 * 100), 1e-6));
  expect(waterLookPoint(const Vec3(5, -12, 7), const Vec3(0, -1, 1)).range, 12);
});

// lake_terrain_world_test.dart, in the roots test
expect(tiles.finerThan(const TileId(12, 1, 2)), isTrue);
```

- [ ] **Step 2: Run them to see them fail**

Run: `flutter test test/features/lake_map/domain/terrain/terrain_lod_selector_test.dart test/features/lake_map/domain/terrain/look_point_test.dart test/features/lake_map/presentation/render/lake_terrain_world_test.dart`
Expected: FAIL to compile, naming `refines`, `range` and `finerThan`.

- [ ] **Step 3: Implement**

In the selector, `refines` is passed to `_refine`, whose `consider` returns before it queues a tile `refines` rejects. The streamer passes `refines: _tiles.finerThan` to `select` and the range to `lookAt`. `SeaTerrainTiles` and its tests take the new `lookAt` argument (the squares ignore it).

- [ ] **Step 4: Run them to see them pass**

Run: the command of Step 2, plus `test/features/lake_map/domain/terrain/sea/sea_terrain_tiles_test.dart test/features/lake_map/presentation/site_lake_scene_test.dart test/features/lake_map/presentation/lake_map_page_test.dart`.
Expected: all pass. `wc -l lib/features/lake_map/presentation/render/terrain_streamer.dart` is at most 783.

- [ ] **Step 5: Commit**

```bash
git add lib/features/lake_map test/features/lake_map
git commit -m "feat(lake-map): split a terrain tile only where finer tiles would show more"
```

---

### Task 4: The sea terrain with its patches

**Files:**
- Modify: `lib/features/lake_map/domain/terrain/sea/sea_terrain_tiles.dart`, `sea_squares.dart` (a getter), `lib/features/lake_map/data/sea_terrain.dart`
- Test: `test/features/lake_map/domain/terrain/sea/sea_terrain_tiles_test.dart`, `test/features/lake_map/data/sea_terrain_test.dart`

**Interfaces:**
- Consumes: Tasks 1 to 3.
- Produces:
  - `SeaSquares.ownGrid` (`SeaGrid?`, the place's grid while held).
  - `SeaTerrainTiles({..., required SeaCell place, required List<SeaPatchStage> patchStages, required SeaPatchLoader loadPatch, required Set<String> sharperSources})`. Its `roots`, `takeChanged`, `decode` and `finerThan` count the patches held.
  - `typedef SeaPatchSource = Future<SeaSquareAnswer> Function(GeoPoint place, SeaPatchStage stage);`
  - `TerrainWorld seaTerrainOf(GeoPoint place, {required SeaSquareLoader load, required SeaPatchSource loadPatch})`. `id` is `'sea:<lat>,<lon>'` of the place with five decimals. `maxZoom` is `rootZoom + kSeaDetailLevels`, with `const int kSeaDetailLevels = 5`.
  - `SeaPatchSource seaPatchLoader({required Future<BathymetryGrid?> Function(GeoPoint center, double spanMeters, {int? maxDim}) getGridForSpan, required Future<bool> Function(GeoPoint center, {double? spanMeters}) hasCachedAnswer})`.
  - `const Set<String> kSeaSharperSources` (the NOAA coastal DEM's and swissBATHY3D's ids) and `List<SeaPatchStage> seaPatchStages()` (from `BathymetryLodStage`, `overview` left out).

- [ ] **Step 1: Write the failing tests**

`sea_terrain_tiles_test.dart` (the `tiles` helper gains `place: (lat: 10.02, lon: 20.02)`, `patchStages`, a patch fake and `sharperSources: {'test'}`, the fixtures' source id):

1. `'a tile is split only as far as a held grid has cells for it'`: with the own grid held (111 m cells), `finerThan(id)` is true for a root at zoom 13 only if `seaZoomForCells(110, 10.02) > 13`; assert `finerThan(t) == (t.z < own.finestZoom)` for the root, a child and a grandchild over the place, and false for a tile outside every grid. (Review Focus 4.)
2. `'a patch that arrives is reported, drawn and lets finer tiles in'`: own grid held, `takeChanged()`; two looks at range 300 and a rest; answer the patch request with a 1 km grid of 10 m cells and depth 5: `onChanged` called, `takeChanged()` has one box around the patch, a tile over the place at zoom 15 decodes to elevation near -5 at its centre, and `finerThan` is now true for that tile. (Review Focus 5.)
3. `'no patch is asked for where the own square is from a coarse source'`: `sharperSources: {'noaa_dem'}` with the fixtures' `'test'` grids: looks and rests: the patch fake was never asked.
4. `'a closed source closes its patches'`: close with a patch request open; answer it; elapse 5 minutes: no pending timers, `onChanged` not called.

`sea_terrain_test.dart`:

```dart
Future<SeaSquareAnswer> noPatch(GeoPoint _, SeaPatchStage _) async => dry;

test('a sea terrain can be drawn five levels below its roots', () {
  final terrain = seaTerrainOf(place, load: noWater, loadPatch: noPatch);
  expect(terrain.rootZoom, 13);
  expect(terrain.maxZoom, 18);
  expect(terrain.fineLevels, 0);
});

test('a terrain is named by its place, since a patch is the place\'s own', () {
  TerrainWorld at(GeoPoint p) => seaTerrainOf(p, load: noWater, loadPatch: noPatch);
  const here = GeoPoint(10.011, 20.011), near = GeoPoint(10.019, 20.019);
  expect(at(here).id, isNot(at(near).id));
  expect(at(here).id, at(here).id);
  expect(at(here).revision, at(near).revision, reason: 'one square under both');
});

test('the patch stages are the seascape\'s, widest first', () {
  expect(seaPatchStages(), const [
    SeaPatchStage(spanMeters: 6000, maxCells: 120),
    SeaPatchStage(spanMeters: 4000, maxCells: 120),
    SeaPatchStage(spanMeters: 1000, maxCells: 600),
  ]);
  expect(kSeaSharperSources, {'noaa_dem', 'swissbathy3d'});
});

test('the patch loader asks at the place itself, with the stage\'s span and cell cap', () async {
  final calls = <String>[];
  final load = seaPatchLoader(
    getGridForSpan: (c, span, {maxDim}) async {
      calls.add('grid ${c.latitude},${c.longitude} $span $maxDim');
      return null;
    },
    hasCachedAnswer: (c, {spanMeters}) async {
      calls.add('row ${c.latitude},${c.longitude} $spanMeters');
      return true;
    },
  );
  final answer = await load(place, const SeaPatchStage(spanMeters: 1000, maxCells: 600));
  expect(calls, ['grid 10.013,20.017 1000.0 600', 'row 10.013,20.017 1000.0']);
  expect(answer.grid, isNull);
  expect(answer.settled, isTrue);
});

test('a view asks for a patch through the terrain\'s loader, at its place', () {
  fakeAsync((async) {
    final asked = <(GeoPoint, SeaPatchStage)>[];
    final terrain = seaTerrainOf(
      place,
      load: (cell) async => SeaSquareAnswer(
        grid(south: 9.98, west: 19.98, rows: 80, cols: 80, depth: (_, _) => 20, sourceId: 'noaa_dem'),
        settled: true,
      ),
      loadPatch: (p, stage) async {
        asked.add((p, stage));
        return dry;
      },
    );
    final tiles = terrain.openTiles();
    async.flushMicrotasks();
    for (var i = 0; i < 2; i++) {
      tiles.lookAt(latitude: place.latitude, longitude: place.longitude, rangeMeters: 300);
    }
    async.elapse(const Duration(seconds: 1));
    expect(asked, [(place, const SeaPatchStage(spanMeters: 1000, maxCells: 600))]);
    tiles.close();
  });
});
```

Slice 2's test "two places in one cell are one terrain" is replaced by the second test above, and the `maxZoom: 16` line of its first test goes.

- [ ] **Step 2: Run them to see them fail**

Run: `flutter test test/features/lake_map/domain/terrain/sea/sea_terrain_tiles_test.dart test/features/lake_map/data/sea_terrain_test.dart`
Expected: FAIL to compile, naming `loadPatch`, `patchStages`, `seaPatchLoader`, `seaPatchStages`.

- [ ] **Step 3: Implement**

`SeaTerrainTiles` owns a `SeaPatches` whose `ownGrid` is the squares' own grid when its `sourceId` is in `sharperSources`. Every list of held grids becomes the squares' followed by the patches'; `takeChanged` adds the patches' boxes; `lookAt` goes to both; `close` closes both; both reset the roots and call `onChanged`. `finerThan(id)` is true when a held grid whose footprint meets the tile has a `finestZoom` above `id.z`.

- [ ] **Step 4: Run them to see them pass**

Run: the command of Step 2.
Expected: all pass.

- [ ] **Step 5: Final checks and commit**

Run: `dart format .` (expect 0 changed), `flutter analyze` (expect "No issues found!"), `python3.14 scripts/checks/check_docs_links.py` (expect ok).

```bash
git add lib/features/lake_map test/features/lake_map
git commit -m "feat(lake-map): sharper depth patches in the sea terrain"
```

---

## After the review

One fresh review of the whole slice found nothing critical and traced a pack
lake as selecting exactly the tiles it did before. Its three important
findings and its minor ones were fixed in one commit after Task 4, except
two decisions it asked to have confirmed, which are listed last.

Departures from the spec:

- **The lake pack counts as a source patches sharpen.** The spec names the
  NOAA coastal DEM and swissBATHY3D only. A place beside a pack lake but
  past its 150 m shore tolerance has its own square from the pack, which
  serves finer cells for a smaller span, and the seascape gives such a site
  its patches today. Left out, those sites would lose detail when sea sites
  switch over. `seaSourceSharpens` therefore also accepts a `lakepack:`
  grid.

Departures from this plan:

- **A patch must come from a source patches sharpen, not only have closer
  cells.** The plan judged "finer" by cell size. Against the shapes the
  real sources return that fails: a NOAA own square is 256 cells
  block-averaged by three, 94 m a cell, while GMRT answers any span in its
  native cells of 61 by 55 m. A GMRT patch, served because NOAA was down or
  had too little at the edge of a DEM, was held over the NOAA square. Both
  conditions now apply, and the test uses the real shapes.
- **The ranks are walked from the top down**, stopping at the first that
  holds a point with its full weight. Deep tiles lie inside a patch, where
  only the patch decides, and sampling every grid below it made a cut cost
  7 ms where 1.2 ms is enough.
- **An answer that lands while the camera is moving asks for nothing.** The
  next stage is weighed when the camera rests.
- **The own square arriving re-weighs the last rested look**, so a diver
  who steered before the square came does not have to move again.
- `seaZoomForCells` gives 0 for a size or latitude that is no number. A
  test ties `kSeaMeshQuads` to the selector's mesh. The doc comment on
  `seaTerrainOf` no longer promises one level over every base square: one
  whose cells are no finer than a root's mesh is not split.

Rulings on what the reviewer set aside: the back-off that never gives up and
is counted per stage stands, as the plan and slice 2 have it; a step around
a patch's holes stands, since the holes show the own square; a NOAA patch
resampled by its server can make the finest zoom a level or two deeper than
the survey deserves, which costs tiles and shows nothing wrong.

For the maintainer to confirm:

- **The first touch asks for the 1 km patch.** A site view opens 358 m from
  its site, inside that stage's range, so the first drag of any kind and a
  250 ms rest ask for it. Opening itself asks for nothing. The seascape
  asks only at zoom 6.5 of 8. The cost is one request per site, cached for
  good, for sites on the three sharper sources only.
- **At its finest zoom a tile has one to two mesh vertices to a grid
  cell**, not aligned to the cells, as a pack lake has one to a pixel. A
  feature one cell wide can be drawn below its full height. One level
  deeper would guarantee two vertices at four times the tiles.

Carried into slice 5:

- The host builds one `seaPatchLoader` beside its one `seaSquareLoader`.
- A test that a view opened on a focus asks for no patch before the diver
  steers: the guard is the view's, and no test below the view can pin it.
- The credit lists a patch's source with the squares', and the tile
  activity mark shows while a patch loads.
- Two sites in one cell are two terrains now, so a host's view key changes
  when the pane moves from one to the other.
