# Unified 3D Terrain, Slice 2: A Sea Terrain Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A `TerrainWorld` exists for any place at sea: its tiles are cut from depth grids, it opens on the place's own square alone, grows by lattice squares once the camera has moved and rested, and tells the streamer which tiles to build again. No screen uses it yet.

**Architecture:** Pure Dart under `lib/features/lake_map/domain/terrain/sea/` turns depth grids into Terrarium tiles (`SeaGrid`, `seaTileFrom`) and loads squares one at a time (`SeaSquares`). `TerrainTileSource` grows from "decode a tile" into the live half of a terrain: its roots, the boxes whose data changed, and where the camera looks. The selector takes roots that change, the streamer builds changed tiles again while the old ones stay on screen, and `seaTerrainOf` assembles the world from two repository calls.

**Tech Stack:** Flutter, Dart, flutter_scene 0.24 (Flutter GPU), flutter_test, fake_async, clock.

**Spec:** `docs/design/specs/2026-12-27-unified-3d-terrain-view-design.md`, section "2. A sea terrain", and the rest of section 1's list that slice 1 left out. This is slice 2 of the six in its Delivery section.

## Global Constraints

- Starting state is this branch after slice 1 (commit `95f0ff6e561`), which sits on the tip of pull request #6217.
- Nothing a diver can see or measure changes. A pack lake keeps its roots, zoom range, two virtual levels, water level, tile reads and view restarts. No host builds a sea terrain in this slice.
- Opening asks for one square: the place's own. Lattice squares are asked for only after the camera has moved and rested for `kDepthSettleDelay` (250 ms), at most `kDepthMaxSquares` (16) held, at most `kDepthMaxInFlight` (4) loading, counted by the view. Those three numbers are the 2D layer's and are read from where it reads them, never copied.
- A square is never asked for twice while its answer is held. A square without a definite answer is asked again after 1 s, doubling to 60 s, counted per square.
- Nothing is invented: a cell no grid measured stays empty, and a hole in one grid is filled only by another grid's measured value.
- Roots sit at zoom 13. Elevation is `-depth`, Terrarium encoded, with a one pixel border.
- Domain files under `lib/features/lake_map/domain/` import no Flutter and nothing from `presentation/`. `depth_lattice.dart` imports `flutter_map`, so only the assembly file under `lib/features/lake_map/data/` may import it.
- Files stay under 800 lines. `terrain_streamer.dart` is 791: Task 5 moves its two material functions out before it adds anything.
- `TerrainStreamer` and the tick of `LakeTerrainView` cannot run in a test (they need the GPU). Every rule they apply lives in a pure helper with its own test; the wiring is checked by `flutter analyze`, the existing widget tests and the final review.
- No em dashes or en dashes as prose punctuation anywhere. No mention of any AI tool in commits, PR text or code.
- Run only the test files this plan names, by path. `dart format .` and `flutter analyze` before each commit.

## Decisions this plan makes

The spec leaves these to the builder.

| Question | Chosen | Why |
| --- | --- | --- |
| Where sea code lives | `lib/features/lake_map/domain/terrain/sea/`, assembly in `lib/features/lake_map/data/sea_terrain.dart` | Beside the tile types it produces. |
| Tile pixel size | 128 inner pixels plus the border, at every zoom | At zoom 13 a pixel is at most 38 m, finer than a base square's 67 m cells. |
| Finest zoom | 14, no virtual levels | The first zoom at which a 64 quad mesh cell (38 m) is finer than a base cell everywhere. Slice 4 raises it where a patch exists. |
| Resampling | Bilinear between four measured cells, else the nearest cell's own value | The mesh builder's own rule, so a hole keeps its shape. |
| Blend curve | Weight `inset / 1000 m` clamped to 0..1, where inset is the distance to the grid's nearest edge. Same kind: weighted mean. A preferred kind over a lesser one: `lesser + (preferred - lesser) * weight` | Continuous at every footprint edge, linear across an overlap narrower than 1 km, and no threshold is needed: a narrower overlap is a steeper ramp. |
| "The camera has moved" | The looked-at point lies more than 500 m from where the view opened looking, or from where it last grew | The view's first frame and its refit of the start pose both read as movement, and must ask for nothing. |
| Looked-at point | Where the view axis meets the water, at most 6 km from the point below the camera | Looking at the horizon would otherwise load squares 15 km away. |
| Squares the camera left | Their grids are let go, except a provisional one, which the repository would resolve again | Bounds memory on a long flight and still never asks twice. |
| A tile nothing is known about yet | Waits for the place's own square if that has never answered; fails (to be retried) if it failed; otherwise is empty | The view's existing loading, empty and stalled states then follow without new code. |
| Identity | `TerrainWorld.id` names the place, `revision` the data | Closes slice 1's carried item. |
| Closing a tile source | `TerrainTileSource.close()` | Closes slice 1's carried item. |

Left for later slices: how far the camera may travel at sea (slice 5 sets it with the camera), the tile activity mark while grids load (slice 5), patches as a third kind (slice 4), and renaming the view state's `_terrain` field (still shared with the open pull request chain).

## Review Focus

1. The view reports camera movement in its first frames. Opening must still ask for exactly one square. Pinned in Task 3.
2. A grid arrives while a tile built from older data is still being fetched or meshed. That tile must be built again, and a tile fetched after the change must not be. Pinned in Task 4.
3. Offline with nothing cached. The own square has no definite answer: its tiles must fail (so the view reports it and retries), not read as "no water", and requests must back off. Pinned in Tasks 3 and 6.
4. A source's hole next to measured cells, with and without a second grid over it. The hole stays a hole, or shows the other grid's measured value, never a mix with nothing. Pinned in Task 2.
5. Two neighbouring tiles cut from the same grids. Their shared edge must be the same heights after meshing, also where a grid's footprint ends inside one of them. Pinned in Task 2.

---

### Task 1: Tile primitives

**Files:**
- Modify: `lib/features/lake_map/domain/terrain/terrarium_decoder.dart`
- Modify: `lib/features/lake_map/domain/terrain/tile_cut.dart`
- Modify: `lib/features/lake_map/domain/terrain/tile_geometry.dart`
- Create: `lib/features/lake_map/domain/terrain/look_point.dart`
- Test: `test/features/lake_map/domain/terrain/terrarium_decoder_test.dart`, `tile_mesh_test.dart` (the `cutTile` group), `tile_geometry_test.dart`, `look_point_test.dart` (new)

**Interfaces:**
- Produces:
  - `DecodedTile(Uint8List rgba, int size, {int pad = 0})`: `pad` border pixels on every side; the tile is the inner `size - 2 * pad`.
  - `void writeTerrarium(Uint8List rgba, int offset, double elevation)`: writes R, G, B and alpha 255. NaN writes four zero bytes.
  - `cutTile(rgba, size, dz, fx, fy, {int pad = 0})`: with a padded parent the cut is taken from the inner pixels and its border from the parent's real neighbours.
  - `double mercXToLon(double x)`, `double mercYToLat(double y)`, `(double lon, double lat) LocalFrame.toLonLat(double x, double z)`.
  - `bool tileMeets(TileId id, LakeBbox box)`: true when the tile and the box share any point, edges included.
  - `(double x, double z) waterLookPoint(Vec3 eye, Vec3 forward, {double reach = kLookReachMeters})` with `const double kLookReachMeters = 6000`.

- [ ] **Step 1: Write the failing tests**

```dart
// terrarium_decoder_test.dart
test('an elevation written as Terrarium reads back within a 256th of a metre', () {
  final rgba = Uint8List(8);
  for (final e in [-10994.0, -25.5, 0.0, 0.004, 8848.86]) {
    writeTerrarium(rgba, 4, e);
    expect(terrariumElevation(rgba[4], rgba[5], rgba[6]), closeTo(e, 1 / 256));
    expect(rgba[7], 255);
  }
  writeTerrarium(rgba, 4, double.nan);
  expect(rgba.sublist(4), [0, 0, 0, 0]);
});

// tile_mesh_test.dart, group cutTile
test('a padded parent gives its real neighbours as the border', () {
  // 6 x 6 with pad 1: the inner 4 x 4 is the tile. Red holds the column.
  final parent = Uint8List(6 * 6 * 4);
  for (var y = 0; y < 6; y++) {
    for (var x = 0; x < 6; x++) {
      parent[(y * 6 + x) * 4] = x;
    }
  }
  final (west, edge) = cutTile(parent, 6, 1, 0, 0, pad: 1);
  expect(edge, 4);
  expect([for (var x = 0; x < 4; x++) west[x * 4]], [0, 1, 2, 3]);
  final (east, _) = cutTile(parent, 6, 1, 1, 0, pad: 1);
  expect([for (var x = 0; x < 4; x++) east[x * 4]], [2, 3, 4, 5]);
});

// tile_geometry_test.dart
test('a local point turns back into the longitude and latitude it came from', () {
  final frame = LocalFrame(8.3, 47.0);
  final (x, z) = frame.toLocal(8.41, 47.06);
  final (lon, lat) = frame.toLonLat(x, z);
  expect(lon, closeTo(8.41, 1e-9));
  expect(lat, closeTo(47.06, 1e-9));
});

test('a tile meets a box that overlaps or touches it and no other', () {
  const id = TileId(13, 4284, 2868);
  final w = mercXToLon(-kOrigin + id.x * tileMercSize(13));
  final e = mercXToLon(-kOrigin + (id.x + 1) * tileMercSize(13));
  final n = mercYToLat(kOrigin - id.y * tileMercSize(13));
  final s = mercYToLat(kOrigin - (id.y + 1) * tileMercSize(13));
  LakeBbox box(double west, double south, double east, double north) =>
      LakeBbox(west: west, south: south, east: east, north: north);
  expect(tileMeets(id, box(w + 0.001, s + 0.001, e - 0.001, n - 0.001)), isTrue);
  expect(tileMeets(id, box(w - 1, s - 1, e + 1, n + 1)), isTrue);
  expect(tileMeets(id, box(e, s, e + 0.01, n)), isTrue, reason: 'shares an edge');
  expect(tileMeets(id, box(e + 0.001, s, e + 0.01, n)), isFalse);
  expect(tileMeets(id, box(w, n + 0.001, e, n + 0.01)), isFalse);
});

// look_point_test.dart
test('looking down, the point is where the view axis meets the water', () {
  final (x, z) = waterLookPoint(const Vec3(10, 100, 20), const Vec3(0, -1, 1));
  expect(x, closeTo(10, 1e-9));
  expect(z, closeTo(120, 1e-9));
});

test('a look towards the horizon reaches no further than the reach', () {
  final (x, z) = waterLookPoint(const Vec3(0, 100, 0), const Vec3(1, -0.001, 0));
  expect(x, closeTo(kLookReachMeters, 1e-6));
  expect(z, 0);
});

test('looking up, or from under water, it is the point below the camera', () {
  expect(waterLookPoint(const Vec3(5, 100, 7), const Vec3(0, 0.2, 1)), (5.0, 7.0));
  expect(waterLookPoint(const Vec3(5, -12, 7), const Vec3(0, -1, 1)), (5.0, 7.0));
});
```

- [ ] **Step 2: Run them to see them fail**

Run: `flutter test test/features/lake_map/domain/terrain/terrarium_decoder_test.dart test/features/lake_map/domain/terrain/tile_mesh_test.dart test/features/lake_map/domain/terrain/tile_geometry_test.dart test/features/lake_map/domain/terrain/look_point_test.dart`
Expected: FAIL to compile, naming `writeTerrarium`, `pad`, `toLonLat`, `tileMeets` and `look_point.dart`.

- [ ] **Step 3: Implement**

`writeTerrarium` clamps `elevation + 32768` to `0 .. 65535.996` before it splits the bytes. `mercYToLat(y)` is `(2 * atan(exp(y * pi / kOrigin)) - pi / 2) * 180 / pi`. `tileMeets` compares in Mercator metres with `<=`. `tile_geometry.dart` imports `lake_pack_manifest.dart` for `LakeBbox`, as `terrain_world.dart` does. `waterLookPoint` uses the selector file's `Vec3`.

- [ ] **Step 4: Run them to see them pass**

Run: the command of Step 2.
Expected: all pass, the existing `cutTile` and geometry tests included.

- [ ] **Step 5: Commit**

```bash
git add lib/features/lake_map/domain/terrain test/features/lake_map/domain/terrain
git commit -m "feat(lake-map): tile borders, Terrarium writing and the way back from the local frame"
```

---

### Task 2: Depth grids as tiles

**Files:**
- Create: `lib/features/lake_map/domain/terrain/sea/sea_grid.dart`
- Create: `lib/features/lake_map/domain/terrain/sea/sea_tile.dart`
- Test: `test/features/lake_map/domain/terrain/sea/sea_grid_test.dart`, `sea_tile_test.dart`

**Interfaces:**
- Consumes: `DecodedTile.pad`, `writeTerrarium`, `mercXToLon`, `mercYToLat` (Task 1); `BathymetryGrid` from `lib/features/bathymetry/domain/bathymetry_grid.dart`.
- Produces:
  - `enum SeaGridKind { lattice, place }`: a later value is preferred where grids overlap.
  - `class SeaGrid`: `SeaGrid(BathymetryGrid grid, this.kind)`; `kind`; `sourceId`; `LakeBbox get footprint` (half a cell beyond the outer cell centres); `double depthAt(double lat, double lon)` (NaN where not measured or outside); `double insetMeters(double lat, double lon)` (distance to the nearest footprint edge, negative outside).
  - `const double kSeaBlendMeters = 1000`, `const int kSeaTilePixels = 128`.
  - `double seaDepthAt(List<SeaGrid> grids, double lat, double lon, {double blendMeters = kSeaBlendMeters})`: NaN where no grid measured the point.
  - `DecodedTile? seaTileFrom(TileId id, List<SeaGrid> grids, {int pixels = kSeaTilePixels, double blendMeters = kSeaBlendMeters})`: size `pixels + 2`, pad 1; null when no inner pixel has a depth.

**Test fixture** (top of both test files, or a shared `sea_fixtures.dart` beside them):

```dart
/// A grid whose south-west cell centre is at [south], [west], [rows] by
/// [cols] cells of [cell] degrees, with [depth] deciding each cell.
BathymetryGrid grid({
  required double south,
  required double west,
  int rows = 40,
  int cols = 40,
  double cell = 0.001,
  required double? Function(int row, int col) depth,
  String sourceId = 'test',
}) => BathymetryGrid(
  originLat: south,
  originLon: west,
  cellSizeLatDeg: cell,
  cellSizeLonDeg: cell,
  rows: rows,
  cols: cols,
  depthsMeters: [
    for (var r = 0; r < rows; r++)
      for (var c = 0; c < cols; c++) depth(r, c),
  ],
  sourceId: sourceId,
  resolutionMeters: cell * 111320,
  fetchedAt: DateTime.utc(2026),
);
```

- [ ] **Step 1: Write the failing tests**

`sea_grid_test.dart`:

```dart
test('a point between cell centres reads the depth between them', () {
  final g = SeaGrid(
    grid(south: 10, west: 20, depth: (r, c) => 10.0 * c),
    SeaGridKind.lattice,
  );
  expect(g.depthAt(10.005, 20.001), closeTo(10, 1e-3));
  expect(g.depthAt(10.005, 20.0015), closeTo(15, 1e-3));
});

test('outside the grid and on an unmeasured cell there is no depth', () {
  final g = SeaGrid(
    grid(south: 10, west: 20, depth: (r, c) => r == 5 && c == 5 ? null : 30),
    SeaGridKind.lattice,
  );
  expect(g.depthAt(9.99, 20.01).isNaN, isTrue);
  expect(g.depthAt(10.005, 20.005).isNaN, isTrue);
});

test('beside a hole a point takes its nearest cell, never part of the hole', () {
  final g = SeaGrid(
    grid(south: 10, west: 20, depth: (r, c) => c == 5 ? null : 30),
    SeaGridKind.lattice,
  );
  // 0.3 of a cell east of column 4: nearer column 4 than the hole.
  expect(g.depthAt(10.005, 20.0043), 30);
  // 0.7 of a cell east of column 4: nearer the hole.
  expect(g.depthAt(10.005, 20.0047).isNaN, isTrue);
});

test('the footprint reaches half a cell beyond the outer cell centres', () {
  final g = SeaGrid(grid(south: 10, west: 20, depth: (_, _) => 1), SeaGridKind.place);
  final f = g.footprint;
  expect(f.south, closeTo(9.9995, 1e-9));
  expect(f.west, closeTo(19.9995, 1e-9));
  expect(f.north, closeTo(10.0395, 1e-9));
  expect(f.east, closeTo(20.0395, 1e-9));
  expect(g.insetMeters(10.0195, 20.0195), closeTo(0.02 * 111320 * cos(10.0195 * pi / 180), 5));
  expect(g.insetMeters(9.99, 20.0195), lessThan(0));
});
```

`sea_tile_test.dart` (the blend tests use grids 0.04 degrees wide so the east and west edges never set the weight):

```dart
SeaGrid flat(double south, double depth, {SeaGridKind kind = SeaGridKind.lattice, double? Function(int, int)? at}) =>
    SeaGrid(grid(south: south, west: 20, rows: 20, depth: at ?? (_, _) => depth), kind);

test('two grids of one kind ramp from one to the other across their overlap', () {
  // A covers latitudes 9.9995 to 10.0195, B 10.0095 to 10.0295: about 1.1 km shared.
  final grids = [flat(10.0, 10), flat(10.01, 20)];
  double at(double lat) => seaDepthAt(grids, lat, 20.02);
  expect(at(10.005), 10);
  expect(at(10.025), 20);
  expect(at(10.0145), closeTo(15, 0.01));
  expect(at(10.0096), closeTo(10, 0.2));
  expect(at(10.0194), closeTo(20, 0.2));
  final ramp = [for (var i = 0; i <= 10; i++) at(10.0095 + i * 0.001)];
  for (var i = 1; i < ramp.length; i++) {
    expect(ramp[i], greaterThanOrEqualTo(ramp[i - 1]));
  }
});

test('a cell only one grid measured keeps that grid\'s depth', () {
  final grids = [flat(10.0, 10, at: (r, c) => r >= 12 ? null : 10), flat(10.01, 20)];
  expect(seaDepthAt(grids, 10.016, 20.02), 20);
});

test('a point no grid measured has no depth', () {
  expect(seaDepthAt([flat(10.0, 10)], 10.5, 20.02).isNaN, isTrue);
  expect(seaDepthAt(const [], 10.0, 20.0).isNaN, isTrue);
});

test('the place\'s own grid wins inside it and gives way towards its edge', () {
  final wide = SeaGrid(
    grid(south: 9.95, west: 19.95, rows: 140, cols: 140, depth: (_, _) => 20),
    SeaGridKind.lattice,
  );
  final own = SeaGrid(grid(south: 10, west: 20, depth: (_, _) => 10), SeaGridKind.place);
  double at(double lat) => seaDepthAt([wide, own], lat, 20.0195);
  expect(at(10.0195), 10, reason: 'more than a kilometre inside');
  expect(at(9.99951), closeTo(20, 0.05), reason: 'at its southern edge');
  expect(at(9.9995 + 500 / 111320), closeTo(15, 0.1), reason: 'half way up the ramp');
  expect(at(9.99), 20, reason: 'outside it');
});
```

```dart
/// The zoom 13 tile over a point.
TileId tileOver(double lat, double lon) =>
    tilesCovering(lon, lat, lon, lat, 13).single;

test('a tile is Terrarium elevation below zero, with a border of one pixel', () {
  final id = tileOver(10.02, 20.02);
  final all = SeaGrid(
    grid(south: 9.9, west: 19.9, rows: 240, cols: 240, depth: (_, _) => 25.5),
    SeaGridKind.place,
  );
  final tile = seaTileFrom(id, [all], pixels: 8)!;
  expect(tile.size, 10);
  expect(tile.pad, 1);
  expect(tile.rgba.length, 10 * 10 * 4);
  for (var i = 0; i < 100; i++) {
    final o = i * 4;
    expect(terrariumElevation(tile.rgba[o], tile.rgba[o + 1], tile.rgba[o + 2]), closeTo(-25.5, 1 / 256));
    expect(tile.rgba[o + 3], 255);
  }
});

test('pixels no grid measured stay clear, and a tile with none is no tile', () {
  final id = tileOver(10.02, 20.02);
  final middle = mercXToLon(-kOrigin + (id.x + 0.5) * tileMercSize(13));
  final west = SeaGrid(
    grid(south: 9.9, west: 19.9, rows: 240, cols: ((middle - 19.9) / 0.001).round(), depth: (_, _) => 5),
    SeaGridKind.place,
  );
  final tile = seaTileFrom(id, [west], pixels: 8)!;
  int alpha(int x, int y) => tile.rgba[(y * 10 + x) * 4 + 3];
  expect(alpha(2, 5), 255);
  expect(alpha(8, 5), 0);
  expect(seaTileFrom(TileId(13, id.x + 40, id.y), [west], pixels: 8), isNull);
});

test('neighbouring tiles share the heights of their common edge', () {
  final left = tileOver(10.02, 20.02);
  final right = TileId(13, left.x + 1, left.y);
  final e = mercXToLon(-kOrigin + (left.x + 1) * tileMercSize(13));
  // One grid over both, and one that ends inside the right tile.
  final grids = [
    SeaGrid(grid(south: 9.9, west: 19.9, rows: 240, cols: 240, depth: (r, c) => 5.0 + r * 0.3 + c * 0.7), SeaGridKind.lattice),
    SeaGrid(grid(south: 9.9, west: e - 0.02, rows: 240, cols: 30, depth: (r, c) => 40.0 + r), SeaGridKind.place),
  ];
  TileMeshData mesh(TileId id) => buildTileMesh(
    TileMeshJob(
      rgba: seaTileFrom(id, grids, pixels: 16)!.rgba,
      size: 18,
      pad: 1,
      groundSize: 4800,
      resolution: 8,
      waterLevel: 0,
      exaggeration: 1,
      zoom: 13,
    ),
  );
  final a = mesh(left), b = mesh(right);
  final n = a.gridSize;
  for (var row = 0; row < n; row++) {
    expect(a.heightGrid[row * n + n - 1], closeTo(b.heightGrid[row * n], 1e-4));
  }
});
```

- [ ] **Step 2: Run them to see them fail**

Run: `flutter test test/features/lake_map/domain/terrain/sea/sea_grid_test.dart test/features/lake_map/domain/terrain/sea/sea_tile_test.dart`
Expected: FAIL to compile, the `sea/` files do not exist.

- [ ] **Step 3: Implement `SeaGrid`**

Depths go into a `Float32List` with NaN for null, once, in the constructor. `depthAt` follows `buildTileMesh`'s `sample`: bilinear when all four cells are measured, else the value of the cell nearest the point. `insetMeters` is the smaller of the north to south distance (`degrees * 111320`) and the east to west one (`degrees * 111320 * cos(lat)`).

- [ ] **Step 4: Implement `seaDepthAt` and `seaTileFrom`**

`seaDepthAt` walks `SeaGridKind.values` in order. Within a kind it takes the mean of the measured depths weighted by `(inset / blendMeters).clamp(1e-3, 1)`. A kind's result replaces nothing with itself, and blends over a lesser kind's result by the largest unfloored weight `(inset / blendMeters).clamp(0, 1)` among its grids.

`seaTileFrom` places pixel `i` (0 to `pixels + 1`) by its global index `id.x * pixels + i - 1`, so the two tiles either side of an edge compute the very same longitude: `lon = mercXToLon((index + 0.5) * tileMercSize(id.z) / pixels - kOrigin)`, and the same for rows with `mercYToLat(kOrigin - ...)`. Latitudes are computed once per row and longitudes once per column.

- [ ] **Step 5: Run them to see them pass**

Run: the command of Step 2.
Expected: all pass.

- [ ] **Step 6: Commit**

```bash
git add lib/features/lake_map/domain/terrain/sea test/features/lake_map/domain/terrain/sea
git commit -m "feat(lake-map): cut terrain tiles from depth grids"
```

---

### Task 3: Squares that load one at a time

**Files:**
- Create: `lib/features/lake_map/domain/terrain/sea/sea_squares.dart`
- Test: `test/features/lake_map/domain/terrain/sea/sea_squares_test.dart`

**Interfaces:**
- Consumes: `SeaGrid`, `SeaGridKind` (Task 2).
- Produces:
  - `typedef SeaCell = ({double lat, double lon});`
  - `class SeaSquareAnswer { const SeaSquareAnswer(this.grid, {required this.settled}); final BathymetryGrid? grid; final bool settled; }`: `settled` says the same answer would come again (a cached grid, or no water). A grid that is not settled is provisional; no grid and not settled is a failure.
  - `typedef SeaSquareLoader = Future<SeaSquareAnswer> Function(SeaCell cell);`
  - `typedef SeaLattice = List<SeaCell> Function(double latitude, double longitude);`: the squares to hold around a point, nearest first.
  - `enum SeaHomeState { pending, held, dry, failed }`
  - `const double kSeaRegrowMeters = 500;`
  - `class SeaSquares`:
    - `SeaSquares({required SeaCell home, required SeaSquareLoader load, required SeaLattice lattice, required Duration settle, required int maxInFlight, double regrowMeters = kSeaRegrowMeters, void Function()? onChanged})`. Asks for `home` in the constructor.
    - `List<SeaGrid> get held`: the home grid first (kind `place`), then lattice grids in the order of the last lattice answer.
    - `SeaHomeState get homeState`; `Future<void> get homeAnswered` (completes with the home square's first answer of any kind, and on `close`).
    - `void lookAt(double latitude, double longitude)`; `List<LakeBbox> takeChanged()` (footprints of grids that came or went since the last call); `void close()`.

**Test fixture:**

```dart
class FakeSquares {
  final asked = <SeaCell>[];
  final _open = <SeaCell, Completer<SeaSquareAnswer>>{};
  int get inFlight => _open.length;
  Future<SeaSquareAnswer> load(SeaCell cell) {
    asked.add(cell);
    return (_open[cell] = Completer()).future;
  }
  void answer(SeaCell cell, SeaSquareAnswer answer) => _open.remove(cell)!.complete(answer);
  void answerAll(SeaSquareAnswer Function(SeaCell) answer) {
    for (final cell in _open.keys.toList()) {
      this.answer(cell, answer(cell));
    }
  }
}

const home = (lat: 10.0, lon: 20.0);
SeaCell square(int i) => (lat: 10.0 + i * 0.06, lon: 20.06);
BathymetryGrid gridAt(SeaCell cell) => grid(south: cell.lat, west: cell.lon, depth: (_, _) => 12);
SeaSquareAnswer cached(SeaCell cell) => SeaSquareAnswer(gridAt(cell), settled: true);
const dry = SeaSquareAnswer(null, settled: true);
const failure = SeaSquareAnswer(null, settled: false);

SeaSquares squares(FakeSquares fake, {int count = 16, void Function()? onChanged}) => SeaSquares(
  home: home,
  load: fake.load,
  lattice: (_, _) => [for (var i = 0; i < count; i++) square(i)],
  settle: const Duration(milliseconds: 250),
  maxInFlight: 4,
  onChanged: onChanged,
);
```

One degree of latitude is 111.32 km, so `lookAt(10.0, 20.0)` then `lookAt(10.01, 20.0)` moves the look point 1.1 km, and `lookAt(10.002, 20.0)` moves it 220 m.

- [ ] **Step 1: Write the failing tests**

Every test runs inside `fakeAsync((async) { ... })` and ends with `s.close()`. Names and what each asserts:

1. `'opening asks for the place's own square and nothing else'`: after construction and `async.elapse(1 minute)`, `fake.asked == [home]`.
2. `'the first frames of a view ask for nothing more'`: `lookAt(10, 20)`, `lookAt(10.0001, 20)`, `lookAt(10.002, 20)`, elapse 10 s: `fake.asked == [home]`. (Review Focus 1.)
3. `'a move and a rest bring the squares around, four at a time'`: `lookAt(10, 20)`, `lookAt(10.01, 20)`, elapse 249 ms: `asked.length == 1`; elapse 1 ms: `asked == [home, square(0), square(1), square(2)]` (home still counts as loading) and `fake.inFlight == 4`. Answer home with `cached(home)` and flush: `asked.last == square(3)`. Answer all with `cached` until no request is open: `asked.length == 17`, `held.length == 17`, `held.first.kind == SeaGridKind.place`, and every other kind is `lattice`.
4. `'a camera still moving waits for its rest'`: `lookAt(10, 20)`, then `lookAt(10.01 + i * 0.01, 20)` every 200 ms for five moves: `asked.length == 1` throughout; elapse 250 ms: more than one asked.
5. `'a camera back where it was asks for nothing'`: `lookAt(10, 20)`, `lookAt(10.01, 20)`, elapse 100 ms, `lookAt(10.0001, 20)`, elapse 10 s: `asked == [home]`.
6. `'a square is asked for once while its answer is held'`: grow as in test 3 with `count: 2` and answer all `cached`; `lookAt(10.02, 20)`, elapse 1 s: `asked.length == 3`.
7. `'no water here is remembered for the life of the view'`: `count: 1`, answer `square(0)` with `dry`; move away with a lattice that no longer lists it and back again: `asked.where((c) => c == square(0)).length == 1`.
8. `'a square the camera left is let go, and read again when it comes back'`: a lattice that returns `[square(0)]` near latitude 10 and `[square(5)]` near latitude 11. Grow at 10.01, answer all `cached`, `takeChanged()`; `lookAt(11, 20)`, elapse 250 ms: `held` no longer contains a grid at `square(0)`, and `takeChanged()` contains `SeaGrid(gridAt(square(0)), SeaGridKind.lattice).footprint`; back at 10.01 and rested: `square(0)` is asked a second time.
9. `'a provisional grid is kept and never asked for again'`: as test 8, but `square(0)` answers `SeaSquareAnswer(gridAt(square(0)), settled: false)`: after leaving and returning, `square(0)` was asked once and is held again.
10. `'a square without a definite answer is asked again after 1, 2, 4 ... 60 seconds'`: answer home with `failure` every time it is asked. The gaps between requests, read from `clock.now()` inside the fake's `load`, are `[1, 2, 4, 8, 16, 32, 60, 60]` seconds. `homeState == SeaHomeState.failed` in between. (Review Focus 3.)
11. `'the own square answers once for everyone waiting'`: `homeState == pending` and `homeAnswered` not complete; answer `cached(home)`: `homeState == held`, the future completes, `takeChanged()` holds the home footprint and `onChanged` was called once. With `dry`: `homeState == dry`, `held` is empty.
12. `'a loader that throws counts as no definite answer'`: the fake's future completes with an error: `homeState == failed` and the square is asked again after 1 s.
13. `'a closed view asks for nothing and takes no late answer'`: grow, `close()` with requests open, answer them, elapse 5 minutes: `held` is empty, `onChanged` never called after `close`, `asked.length` unchanged, `async.pendingTimers` is empty, and `homeAnswered` completes.

- [ ] **Step 2: Run them to see them fail**

Run: `flutter test test/features/lake_map/domain/terrain/sea/sea_squares_test.dart`
Expected: FAIL to compile, `sea_squares.dart` does not exist.

- [ ] **Step 3: Implement `SeaSquares`**

State: the wanted cells in order (home first), the held grids by cell, the dry cells, the provisional grids kept by cell, failures by cell (`count` and `retryAt`, from `clock.now()` of `package:clock`), the cells in flight, one settle timer, one retry timer, the pending changed boxes, the first looked-at point and the last point it grew at.

- `lookAt`: the first call only records the point. Later, a point within `regrowMeters` of the reference (the last grown point, else the first) cancels a waiting settle timer; any other restarts it. Distance is `111320 * sqrt(dLat^2 + (dLon * cos(lat))^2)`.
- On settle: the wanted list becomes home plus the lattice's cells (home left out if listed). Held grids no longer wanted are dropped and their footprints reported; kept provisional grids that are wanted again are held and reported. Then pump.
- Pump: walk the wanted list. Skip a cell that is held, dry or in flight. A failed cell not yet due sets the retry timer to the earliest such time. Otherwise start a request while fewer than `maxInFlight` are open.
- An answer: a grid is held if its cell is still wanted (and kept aside if not settled), and its footprint reported; no grid and settled marks the cell dry; anything else counts a failure and sets `retryAt` to `min(60, 2^(count - 1))` seconds on. A grid clears the cell's failures. Then pump, and call `onChanged` if a box was reported.
- `close`: cancels both timers, completes `homeAnswered`, drops everything held, and makes every later answer and `lookAt` a no-op.

- [ ] **Step 4: Run them to see them pass**

Run: the command of Step 2.
Expected: 13 tests pass.

- [ ] **Step 5: Commit**

```bash
git add lib/features/lake_map/domain/terrain/sea/sea_squares.dart test/features/lake_map/domain/terrain/sea
git commit -m "feat(lake-map): load depth squares around the camera, one square at a time"
```

---

### Task 4: Tile sources with roots and changes

**Files:**
- Modify: `lib/features/lake_map/domain/terrain/terrain_tile_source.dart`
- Modify: `lib/features/lake_map/domain/terrain/terrain_world.dart`
- Modify: `lib/features/lake_map/domain/terrain/terrain_lod_selector.dart`
- Create: `lib/features/lake_map/domain/terrain/tile_rebuilds.dart`
- Modify: `lib/features/lake_map/presentation/render/archive_tile_decoder.dart`
- Modify: `lib/features/lake_map/presentation/render/lake_terrain_world.dart`
- Modify: `lib/features/lake_map/presentation/widgets/site_lake_scene.dart`, `lib/features/lake_map/presentation/pages/lake_map_page.dart` (view keys)
- Test: `terrain_lod_selector_test.dart`, `terrain_world_test.dart`, `tile_rebuilds_test.dart` (new), `archive_tile_decoder_test.dart`, `lake_terrain_world_test.dart`

**Interfaces:**
- Produces:
  - `abstract class TerrainTileSource` (no longer `interface`, so it can carry defaults):
    ```dart
    Future<DecodedTile?> decode(TileId id);
    void clear();
    /// The root tiles to hold now, never empty, all at one zoom.
    List<TileId> get roots;
    /// The boxes whose data changed since the last call.
    List<LakeBbox> takeChanged() => const [];
    /// Called when [roots] or [takeChanged] have news, so a view at rest draws again.
    void Function()? onChanged;
    /// Told where the camera looks on the water, in every frame it moved.
    void lookAt(double longitude, double latitude) {}
    /// Ends whatever the source has under way. Nothing is asked of it afterwards.
    void close() => clear();
    ```
  - `ArchiveTileDecoder extends TerrainTileSource`, with `required this.roots` (`final List<TileId> roots`).
  - `TerrainWorld`: gains `required this.id` (names the place; a host keys its view by `id` and `revision`). Its `roots` getter stays until Task 5.
  - `TerrainLodSelector.roots` becomes settable: `set roots(List<TileId> value)` throws an `ArgumentError` for an empty list or tiles of more than one zoom, in every build mode. The constructor applies the same check.
  - `class TileRebuilds`: `int get asked`; `void mark(Iterable<TileId> tiles)`; `bool isStale(TileId id)`; `void landed(TileId id, int asked)`; `bool forget(TileId id)` (true when it was stale).

- [ ] **Step 1: Write the failing tests**

```dart
// tile_rebuilds_test.dart
const a = TileId(13, 1, 1), b = TileId(13, 2, 1);

test('a tile fetched after its data changed is up to date again', () {
  final r = TileRebuilds()..mark([a]);
  expect(r.isStale(a), isTrue);
  expect(r.isStale(b), isFalse);
  r.landed(a, r.asked);
  expect(r.isStale(a), isFalse);
});

test('a tile fetched before its data changed is built once more', () {
  final r = TileRebuilds();
  final before = r.asked;
  r.mark([a]);
  r.landed(a, before);
  expect(r.isStale(a), isTrue);
  r.landed(a, r.asked);
  expect(r.isStale(a), isFalse);
});

test('a second change during the rebuild keeps the tile out of date', () {
  final r = TileRebuilds()..mark([a]);
  final first = r.asked;
  r.mark([a]);
  r.landed(a, first);
  expect(r.isStale(a), isTrue);
});

test('a tile no longer held is forgotten', () {
  final r = TileRebuilds()..mark([a]);
  expect(r.forget(a), isTrue);
  expect(r.forget(a), isFalse);
  expect(r.isStale(a), isFalse);
});
```

```dart
// terrain_lod_selector_test.dart
test('roots that come and go change what is wanted', () {
  final s = selector();
  final first = s.roots.first;
  final east = TileId(first.z, first.x + 1, first.y);
  s.roots = [first, east];
  var sel = pick(s, const Vec3(0, 3000, 0), {});
  expect(sel.load, containsAll([first, east]));
  s.roots = [east];
  sel = pick(s, const Vec3(0, 3000, 0), {first: TileState.loaded, east: TileState.loaded});
  expect(sel.load.any((t) => t == first), isFalse);
  expect(sel.render, isNot(contains(first)));
  expect(sel.render, contains(east));
});

test('roots must exist and share one zoom', () {
  final s = selector();
  expect(() => s.roots = const [], throwsArgumentError);
  expect(() => s.roots = [const TileId(10, 1, 1), const TileId(11, 2, 2)], throwsArgumentError);
  expect(
    () => TerrainLodSelector(frame: LocalFrame(8.3, 47.0), roots: const [], maxZoom: 17),
    throwsArgumentError,
  );
});
```

```dart
// terrain_world_test.dart: the helper passes id: 'lake-1'
test('it names its place apart from its data', () {
  expect(world().id, 'lake-1');
  expect(world().revision, isNot(world().id));
});

// lake_terrain_world_test.dart
test('a lake is named by its id, and its tiles hold the roots over its box', () {
  final terrain = lakeTerrainOf(water, readTile: reader, rejectTile: rejected);
  expect(terrain.id, water.id);
  final tiles = terrain.openTiles();
  expect(
    tiles.roots,
    tilesCovering(water.bbox.west, water.bbox.south, water.bbox.east, water.bbox.north, water.minZoom),
  );
  expect(tiles.takeChanged(), isEmpty);
  tiles.lookAt(8.5, 47.3); // nothing to follow
  tiles.close();
});
```

`archive_tile_decoder_test.dart`: its three constructions gain `roots: const [TileId(10, 0, 0)]`; no new test.

- [ ] **Step 2: Run them to see them fail**

Run: `flutter test test/features/lake_map/domain/terrain/tile_rebuilds_test.dart test/features/lake_map/domain/terrain/terrain_lod_selector_test.dart test/features/lake_map/domain/terrain/terrain_world_test.dart test/features/lake_map/presentation/render/lake_terrain_world_test.dart test/features/lake_map/presentation/render/archive_tile_decoder_test.dart`
Expected: FAIL to compile, naming `tile_rebuilds.dart`, the `roots` setter, `id` and the decoder's `roots`.

- [ ] **Step 3: Implement**

`TileRebuilds` keeps a change count and, per stale tile, the count at which it went stale: `mark` raises the count first, `asked` is the count, `landed` clears a tile whose mark is not newer than the token. `lakeTerrainOf` passes `id: water.id` and gives the decoder `tilesCovering(bbox, water.minZoom)`. Both hosts build their view key from `terrain.id` in place of the water's id (the two are the same string).

- [ ] **Step 4: Run them to see them pass**

Run: the command of Step 2, plus `test/features/lake_map/presentation/site_lake_scene_test.dart test/features/lake_map/presentation/lake_map_page_test.dart`.
Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add lib/features/lake_map test/features/lake_map
git commit -m "refactor(lake-map): tile sources carry their roots and say what changed"
```

---

### Task 5: The streamer and the view take them up

**Files:**
- Create: `lib/features/lake_map/presentation/render/lake_terrain_material.dart`
- Modify: `lib/features/lake_map/presentation/render/terrain_streamer.dart`
- Modify: `lib/features/lake_map/presentation/render/lake_terrain_view.dart`
- Modify: `lib/features/lake_map/domain/terrain/terrain_world.dart` (drops `roots`)
- Test: `test/features/lake_map/presentation/render/terrain_streamer_test.dart` (import only), `test/features/lake_map/domain/terrain/terrain_world_test.dart`

**Interfaces:**
- Consumes: everything Task 1 and Task 4 produce.
- Produces:
  - `lake_terrain_material.dart` holds `lakeTerrainMaterialPath`, `imageryModeOf` and `applyLakeTerrainLook`, moved unchanged.
  - `TerrainStreamer({..., void Function()? onChanged})`: handed to the tile source. `void cameraAt(vm.Vector3 position, vm.Vector3 forward)`.
  - `TerrainWorld` has no `roots`: the open tile source has them.

- [ ] **Step 1: Move the material functions**

Move the three declarations, update the import in `terrain_streamer_test.dart`, and remove the `roots` test from `terrain_world_test.dart` (Task 4's `lake_terrain_world_test.dart` test covers a lake's roots).

- [ ] **Step 2: Wire the streamer**

- A `TileRebuilds _rebuilds` field. At the top of `update`, a private `_takeChanges()`: sets `selector.roots = _tiles.roots`; for the boxes of `_tiles.takeChanged()` it marks every tile among `_live`, `_inFlight` and `_waiting` that `tileMeets` one of them, and removes the `_dropped` and `_failed` entries that do.
- `selector.missing` is asked with a state that reports a stale tile as `TileState.absent`, so stale tiles join the fetch order. The budget check before the loop becomes per tile: when the live count has reached `maxLive`, only a tile already live is fetched (a rebuild adds none).
- `_fetch` reads `_rebuilds.asked` before it decodes and carries it to where the tile lands. `decoded.pad` is the mesh job's pad when the tile is not cut, and `cutTile` is given it when it is.
- A tile lands through one of two paths, and both first detach the tile it replaces (scene nodes and stats, without keeping it) and then call `_rebuilds.landed`: a blank tile, and `_upload`, which adds the new node before it detaches the old one so a failed upload keeps the old tile. `applyReady` skips a ready tile that is already live only when that tile is not stale.
- `_remove` does not keep a stale tile in `_dropped` (`_rebuilds.forget`).
- `groundAt` and anything else that read `selector.roots.first.z` is unchanged: roots are never empty.
- `cameraAt` passes `frame.toLonLat` of `waterLookPoint(position, forward)` to `_tiles.lookAt`.
- `dispose` clears `_tiles.onChanged` and calls `_tiles.close()` in place of `clear()`.

- [ ] **Step 3: Wire the view**

In `_start`: `final tiles = world.openTiles();`, the selector's `roots: tiles.roots`, the streamer's `tiles: tiles` and `onChanged: _wake`. In `_onTick`, after `moved` is known: `if (moved) t.cameraAt(camera.position, camera.forward);`.

- [ ] **Step 4: Check**

Run: `flutter analyze`
Expected: "No issues found!"
Run: `wc -l lib/features/lake_map/presentation/render/terrain_streamer.dart`
Expected: under 800.
Run: `flutter test test/features/lake_map/presentation/render/terrain_streamer_test.dart test/features/lake_map/domain/terrain/terrain_world_test.dart test/features/lake_map/presentation/site_lake_scene_test.dart test/features/lake_map/presentation/lake_map_page_test.dart test/features/site_scape/presentation/site_terrain_pane_lake_test.dart`
Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add lib/features/lake_map test/features/lake_map
git commit -m "feat(lake-map): build changed tiles again and follow a terrain's roots"
```

---

### Task 6: The sea terrain

**Files:**
- Create: `lib/features/lake_map/domain/terrain/sea/sea_terrain_tiles.dart`
- Create: `lib/features/lake_map/data/sea_terrain.dart`
- Modify: `lib/features/bathymetry/domain/depth_lattice.dart` (gains `kDepthSettleDelay`)
- Modify: `lib/features/bathymetry/presentation/depth_contours_layer.dart` (exports it from there)
- Test: `test/features/lake_map/domain/terrain/sea/sea_terrain_tiles_test.dart`, `test/features/lake_map/data/sea_terrain_test.dart`

**Interfaces:**
- Consumes: `SeaSquares`, `SeaSquareLoader`, `SeaLattice`, `SeaHomeState` (Task 3); `seaTileFrom` (Task 2); `TerrainTileSource`, `TerrainWorld` (Tasks 4 and 5); `tileMeets` (Task 1).
- Produces:
  - `class SeaTerrainTiles extends TerrainTileSource`: `SeaTerrainTiles({required SeaCell home, required LakeBbox homeBox, required int rootZoom, required SeaSquareLoader load, required SeaLattice lattice, required Duration settle, required int maxInFlight, int pixels = kSeaTilePixels})`.
  - `const int kSeaRootZoom = 13`, `const int kSeaMaxZoom = 14`.
  - `TerrainWorld seaTerrainOf(GeoPoint place, {required SeaSquareLoader load, int maxZoom = kSeaMaxZoom})`.
  - `SeaSquareLoader seaSquareLoader({required Future<BathymetryGrid?> Function(GeoPoint center) getGrid, required Future<bool> Function(GeoPoint center) hasCachedAnswer})`.
  - `List<SeaCell> seaLatticeAround(double latitude, double longitude)`.

- [ ] **Step 1: Write the failing tests**

`sea_terrain_tiles_test.dart`, with Task 3's `FakeSquares`, `home`, `square`, `cached`, `dry`, `failure`, a `homeBox` of 0.04 degrees a side from the home cell, and a root tile `id = tilesCovering(20.02, 10.02, 20.02, 10.02, 13).single`. Each test closes its source.

1. `'the roots cover the place's own box before anything has answered'`: `tiles.roots == tilesCovering(homeBox..., 13)` and is not empty.
2. `'a tile waits for the own square's first answer, then is cut from it'`: `decode(id)` does not complete; answer `cached(home)`: it completes with a tile of size 130 and pad 1.
3. `'no water at the place is an empty tile'`: answer `dry`: `decode(id)` completes with null.
4. `'an own square without an answer fails its tiles'`: answer `failure`: `decode(id)` throws a `StateError`, and so does a second `decode` asked before the retry. (Review Focus 3.)
5. `'a tile outside every held grid is empty at once'`: `decode(TileId(13, id.x + 50, id.y))` completes with null while home is still pending.
6. `'a square that arrives is reported, adds its roots, and is drawn'`: answer home, `takeChanged()`; `lookAt(20.0, 10.0)`, `lookAt(20.0, 10.01)`, elapse 250 ms, answer `square(0)` with `cached`: `onChanged` was called, `takeChanged()` has one box that contains the grid's footprint and is wider than it by less than 0.001 degrees, and `roots` now includes `tilesCovering(20.07, 10.01, 20.07, 10.01, 13).single`.
7. `'a square the camera left takes its roots with it'`: with the two-place lattice of Task 3's test 8, after leaving, `roots` no longer includes the tile over `square(0)` and `takeChanged()` reports its box.
8. `'a closed source lets a waiting tile go'`: `decode(id)` pending, `close()`: the future completes with an error, and `async.pendingTimers` is empty.

`sea_terrain_test.dart`:

```dart
const place = GeoPoint(10.013, 20.017);

test('a place at sea is a terrain around its own square', () {
  final terrain = seaTerrainOf(place, load: (_) async => const SeaSquareAnswer(null, settled: true));
  final centre = BathymetryRepository.cellPoint(BathymetryRepository.quantize(place));
  expect(terrain.id, startsWith('sea:'));
  expect(terrain.revision, BathymetryRepository.keyFor(centre));
  expect(terrain.waterLevelM, 0);
  expect(terrain.rootZoom, 13);
  expect(terrain.maxZoom, 14);
  expect(terrain.fineLevels, 0);
  expect((terrain.bounds.south + terrain.bounds.north) / 2, closeTo(centre.latitude, 1e-9));
  expect((terrain.bounds.north - terrain.bounds.south) * 111320, closeTo(8000, 1));
  expect(
    (terrain.bounds.east - terrain.bounds.west) * 111320 * cos(centre.latitude * pi / 180),
    closeTo(8000, 1),
  );
});

test('two places in one cell are one terrain, and another cell is another', () {
  TerrainWorld at(GeoPoint p) => seaTerrainOf(p, load: (_) async => const SeaSquareAnswer(null, settled: true));
  expect(at(const GeoPoint(10.011, 20.011)).id, at(const GeoPoint(10.019, 20.019)).id);
  expect(at(const GeoPoint(10.011, 20.011)).id, isNot(at(const GeoPoint(10.031, 20.011)).id));
});

test('every view opens tiles of its own, asking for the own square', () {
  final asked = <SeaCell>[];
  final terrain = seaTerrainOf(place, load: (cell) async {
    asked.add(cell);
    return const SeaSquareAnswer(null, settled: true);
  });
  final a = terrain.openTiles(), b = terrain.openTiles();
  expect(a, isNot(same(b)));
  expect(asked, [BathymetryRepository.quantize(place), BathymetryRepository.quantize(place)]);
  a.close();
  b.close();
});

test('the lattice around a point is the 2D layer\'s, nearest first, sixteen at most', () {
  final cells = seaLatticeAround(10.02, 20.02);
  expect(cells.length, kDepthMaxSquares);
  expect(cells.toSet().length, cells.length);
  for (final c in cells) {
    // Lattice rows lie 0.06 degrees apart, and every square is a cache cell.
    expect((c.lat / 0.06 - (c.lat / 0.06).round()).abs(), lessThan(1e-6));
    expect(BathymetryRepository.quantize(BathymetryRepository.cellPoint(c)), c);
  }
  double far(SeaCell c) {
    final dLat = c.lat + 0.01 - 10.02;
    final dLon = (c.lon + 0.01 - 20.02) * cos(10.02 * pi / 180);
    return dLat * dLat + dLon * dLon;
  }
  expect(far(cells.first), lessThan(0.06 * 0.06));
  expect(far(cells.first), lessThan(far(cells.last)));
});

test('the loader tells a cached answer from a provisional one and a failure', () async {
  final g = grid(south: 10, west: 20, depth: (_, _) => 3);
  SeaSquareLoader of(BathymetryGrid? grid, bool row) =>
      seaSquareLoader(getGrid: (_) async => grid, hasCachedAnswer: (_) async => row);
  const cell = (lat: 10.0, lon: 20.0);
  expect((await of(g, true)(cell)).settled, isTrue);
  expect((await of(g, false)(cell)).settled, isFalse);
  expect((await of(g, false)(cell)).grid, same(g));
  expect((await of(null, true)(cell)).settled, isTrue);
  expect((await of(null, false)(cell)).settled, isFalse);
});

test('the loader asks at the centre of the cell', () async {
  GeoPoint? asked;
  await seaSquareLoader(
    getGrid: (c) async { asked = c; return null; },
    hasCachedAnswer: (_) async => true,
  )((lat: 10.0, lon: 20.0));
  expect(asked, BathymetryRepository.cellPoint((lat: 10.0, lon: 20.0)));
});
```

- [ ] **Step 2: Run them to see them fail**

Run: `flutter test test/features/lake_map/domain/terrain/sea/sea_terrain_tiles_test.dart test/features/lake_map/data/sea_terrain_test.dart`
Expected: FAIL to compile, both files are missing.

- [ ] **Step 3: Implement `SeaTerrainTiles`**

It owns a `SeaSquares` and forwards `lookAt` (note the argument order: the source takes longitude first, the squares latitude first), `close` and `onChanged`. `roots` are the tiles at `rootZoom` covering `homeBox` and every held grid's footprint, home's first, without repeats, computed again after each change. `takeChanged` widens each box by one root pixel, `360 / ((1 << rootZoom) * pixels)` degrees, on every side, since a tile's border pixel lies half a pixel outside it; `decode` gathers the held grids whose widened footprint meets the tile. `decode` loops: cut the tile; if it has data return it; if the tile does not meet `homeBox`, or the home square is held or dry, return null; if it failed, throw a `StateError`; if it is pending, await `homeAnswered` and go round again. After `close` it throws.

- [ ] **Step 4: Implement the assembly**

`kDepthSettleDelay` moves to `depth_lattice.dart`; the layer adds it to its existing `export ... show` line and drops its own declaration. `seaTerrainOf` quantizes the place, takes the cell's centre, and builds the box `BathymetryResolver.defaultSpanMeters` wide around it. `id` is `'sea:<lat>,<lon>'` of the cell, each with five decimals. `seaLatticeAround` calls `depthSquaresForView` at `kDepthMinZoom` with a view 0.3 degrees of latitude either side of the point and `0.3 / cos(lat)` of longitude (latitude kept within 85 degrees, longitudes within 180), and returns the squares' cells.

- [ ] **Step 5: Run them to see them pass**

Run: the command of Step 2, plus `test/features/bathymetry/presentation/depth_contours_layer_test.dart` if it exists.
Expected: all pass.

- [ ] **Step 6: Final checks and commit**

Run: `dart format .` (expect 0 changed), `flutter analyze` (expect "No issues found!"), `python3.14 scripts/checks/check_docs_links.py` (expect ok).

```bash
git add lib/features/lake_map lib/features/bathymetry test/features/lake_map
git commit -m "feat(lake-map): a terrain for any place at sea"
```

---

## After the review

One fresh review of the whole slice found nothing critical. It traced the pack
lake path as unchanged and found no height step across 173 pairs of
neighbouring tiles. Its four important findings and its minor ones were all
fixed, in one commit after Task 6. Where the fix departs from this plan or
from the spec, it is listed here.

Departures from the spec:

- **The root zoom follows the latitude.** The spec names one fixed zoom, 13.
  A tile shrinks with the cosine of the latitude, so at zoom 13 a view at 70
  degrees north held about 350 roots after one growth, more than a phone's
  tile budget. `seaRootZoomAt` picks the coarsest zoom at which a tile is no
  wider on the ground than a row of the depth lattice: 13 from the equator
  to 47 degrees, 12 to 70, 11 to 80. A root is then 3.3 to 6.7 km wide
  everywhere, and the finest zoom is one below the roots. The spec's reason
  for zoom 13 (a tile no wider than a lattice step) is kept; its number is
  not.
- **Squares the camera left do not pass through the streamer's dropped-tile
  cache.** A tile under a grid that went is out of date, since its blend may
  differ when the camera returns, so it is cut again.

Departures from this plan:

- **A provisional grid is remembered by the loader, not by each view.**
  `seaSquareLoader` keeps the last 32 for as long as it lives, and
  `SeaSquares` lets every square go alike. Kept per view, a provisional own
  square was resolved over the network again by every new view, and a view
  starts over on each step of the depth slider.
- **A tile waits for a request for the own square that is under way** in
  place of failing at once. A tile then fails once per failed request, so
  the view's "out of reach after two failures" counts real attempts.
- **Every answer for the own square is reported**, with the place's box as
  changed when the square turned out to be out of reach or without water.
- **Tiles are cut one to a turn of the event loop**, since the cut runs on
  the UI isolate and a view asks for several tiles in a frame.
- **Changes are taken up when the source reports them**, not with the next
  frame, and a fetch notes what it knows of after its data is in hand. A
  tile cut after a change is then never marked as older than it.
- **The view reports the camera only once the diver has steered it.** The
  fitting of the start pose and terrain loading under the camera both move
  it, and neither is a reason to load more. The 500 m threshold stays as the
  second guard.
- `lookAt` takes named arguments on both the tile source and the squares, a
  look point that is no number is passed over, the lattice reaches across
  the antimeridian, a rebuilt tile starts with the map imagery its
  predecessor showed, and a view that closes no longer logs its waiting
  tiles as failed.
- The streamer's private tile records sit in a part file,
  `terrain_streamer_tiles.dart`, to keep the streamer under 800 lines. It is
  at 773.

Carried into later slices:

- Slice 5 builds one `seaSquareLoader` for the session, in a provider, and
  hands it to every sea terrain. A loader per view would bring the first
  finding back.
- Slice 5 sets how far the camera may travel at sea, shows the tile activity
  mark while grids load, lists the sources of the grids drawn, and decides
  what a host's view key does when lake pack coverage loads after a view was
  built.
- A view that starts over (a step of the depth slider) opens on the own
  square again and loses the squares flown to. That is how hosts restart a
  view today; slice 5 weighs whether it matters at sea.
- If device tests show dropped frames while tiles are cut, the cut moves to
  the mesh workers: the grids are typed lists and cross an isolate boundary
  as they are.
- The streamer has about 25 lines left before the limit. The next slice that
  adds to it moves its map imagery handling into a file of its own first.
