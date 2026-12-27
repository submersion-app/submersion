# Unified 3D Terrain, Slice 1: The Renderer Reads a Terrain Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `LakeTerrainView` and `TerrainStreamer` draw from a terrain description and a tile source instead of a `LakeWater` and two byte callbacks, with no visible change.

**Architecture:** Two small pure types join the lake map's terrain domain: `TerrainTileSource` (decoded elevation tiles by id) and `TerrainWorld` (box, water level, zoom range, revision, and how to open a tile source). `ArchiveTileDecoder` becomes the pack's `TerrainTileSource`, and one function, `lakeTerrainOf`, builds a `TerrainWorld` from a `LakeWater`. The two hosts (`SiteLakeScene`, `LakeMapPage`) call it and still own everything else that is lake specific.

**Tech Stack:** Flutter, Dart, flutter_scene 0.24 (Flutter GPU), Riverpod, flutter_test.

**Spec:** `docs/design/specs/2026-12-27-unified-3d-terrain-view-design.md`, section "1. The renderer reads a terrain, not a lake". This plan is slice 1 of the six in its Delivery section. Slices 2 to 6 get their own plans.

## Global Constraints

- Starting state is the tip of pull request #6217 (`refs/remotes/pr/6217`, commit `a8ee15cd09c` when this plan was written), not `main`. Every path and line in this plan is from that tree.
- Nothing a diver can see or measure changes: same roots, same zoom range, two virtual levels, same water level, same camera start and bounds, same view keys.
- No em dashes or en dashes as prose punctuation anywhere (code, comments, docs, strings, commits).
- No mention of any AI tool in commits, PR text or code.
- Files stay under 800 lines. `lake_terrain_view.dart` is 608 and `terrain_streamer.dart` is 795: this slice must not grow the streamer.
- Imports grouped dart, flutter, packages, local. Domain files under `lib/features/lake_map/domain/` import no Flutter and nothing from `presentation/`.
- A test that replaces `LakeTerrainView.initializeRenderer` puts it back (the helpers in `test/features/lake_map/presentation/lake_map_fixtures.dart` already do).
- Run only the test files this plan names, by path. `dart format .` and `flutter analyze` before each commit.
- The spec lists two more things the description will carry: root tiles that follow the camera, and a way for a source to say a tile's data changed. Both arrive in slice 2, with the code that uses them. Do not add them here.
- The box stays a `LakeBbox`. It is four edges and nothing about a lake, the camera builders (`lakeStartCamera`, `refitLakeStart`, `lakeChartCamera`) already take exactly that, and the spec leaves names to the builder. The camera files are not touched in this slice.
- `LakeSiteOverlay` keeps its `LakeWater` in this slice. The spec moves it to the terrain description; that happens in slice 5, where the first scene without a lake needs it.

## Review Focus

1. A host rebuilds and hands the view a new `TerrainWorld` object for the same lake (it does on every build). The view must keep its state, camera and loaded tiles. Pinned in Task 3.
2. An offline copy of another archive revision is on the device. The view must draw the copy's revision, box and zoom range, not the published water's. Pinned in Task 3 (migrated tests).
3. A pack release corrects a lake's level while its archive stays the same. The view must start over with the new level. Pinned in Task 3 (migrated tests).
4. A cached tile's bytes are damaged. They must still be dropped from the tile cache through the terrain's source, so the retry reads fresh bytes. Pinned in Task 2 and Task 3.
5. A description that cannot be drawn (finest zoom below the root zoom, negative virtual levels). It must fail loudly where it is built, not as an empty view. Pinned in Task 2.

---

### Task 1: Start from the pull request chain

**Files:**
- No source changes.

**Interfaces:**
- Produces: a branch whose tree is `refs/remotes/pr/6217` plus this branch's docs commits, with generated code in place.

- [ ] **Step 1: Check whether the chain has merged**

Run: `gh pr view 6217 --json state,mergedAt --jq '"\(.state) \(.mergedAt)"'`
If `MERGED`: run `git fetch origin main && git merge --no-edit origin/main` and skip Step 2.
If `OPEN`: continue.

- [ ] **Step 2: Bring in the chain tip**

Run: `git fetch origin pull/6217/head:refs/remotes/pr/6217 && git merge --no-edit refs/remotes/pr/6217`
Expected: a merge commit, no conflicts (this branch only added files under `docs/design/`).

- [ ] **Step 3: Refresh the worktree**

Run, in order: `git submodule update --init --recursive`, `flutter pub get`, then `dart run build_runner build --delete-conflicting-outputs` in the background, unfiltered. Wait for the task to exit; its last line reads "Built with build_runner".

- [ ] **Step 4: Confirm the starting state is green**

Run: `flutter analyze`
Expected: "No issues found!"
Run: `flutter test test/features/lake_map/presentation/site_lake_scene_test.dart test/features/lake_map/presentation/lake_map_page_test.dart test/features/lake_map/presentation/render/archive_tile_decoder_test.dart`
Expected: all pass. A failure here is the chain's, not this slice's: stop and report it.

---

### Task 2: The tile source and the terrain description

**Files:**
- Create: `lib/features/lake_map/domain/terrain/terrain_tile_source.dart`
- Create: `lib/features/lake_map/domain/terrain/terrain_world.dart`
- Create: `lib/features/lake_map/presentation/render/lake_terrain_world.dart`
- Modify: `lib/features/lake_map/presentation/render/archive_tile_decoder.dart` (class header)
- Modify: `lib/features/lake_map/presentation/render/terrain_streamer.dart:139-160` (constructor)
- Modify: `lib/features/lake_map/presentation/render/lake_terrain_view.dart:382-386` (the `TerrainStreamer(` call)
- Test: `test/features/lake_map/domain/terrain/terrain_world_test.dart`
- Test: `test/features/lake_map/presentation/render/lake_terrain_world_test.dart`

**Interfaces:**
- Consumes: `TileId`, `tilesCovering` (`domain/terrain/tile_geometry.dart`); `DecodedTile` (`domain/terrain/terrarium_decoder.dart`); `LakeBbox`, `LakeWater` (`domain/entities/lake_pack_manifest.dart`); `LakePackCoverage.revisionOf` (`domain/services/lake_pack_coverage.dart`); `TileBytesReader`, `TileBytesRejected`, `ArchiveTileDecoder` (`presentation/render/archive_tile_decoder.dart`).
- Produces:

```dart
// terrain_tile_source.dart
abstract interface class TerrainTileSource {
  /// The decoded tile, null only where the terrain has none. Throws when it
  /// cannot be read or does not decode; the next call reads it again.
  Future<DecodedTile?> decode(TileId id);

  /// Lets go of whatever decoded tiles it keeps.
  void clear();
}

// terrain_world.dart
class TerrainWorld {
  const TerrainWorld({
    required this.revision,
    required this.bounds,
    required this.waterLevelM,
    required this.rootZoom,
    required this.maxZoom,
    this.fineLevels = 2,
    required this.openTiles,
  });
  final String revision;
  final LakeBbox bounds;
  final double waterLevelM;
  final int rootZoom;
  final int maxZoom;
  final int fineLevels;
  final TerrainTileSource Function() openTiles;
  List<TileId> get roots;
}

// lake_terrain_world.dart
TerrainWorld lakeTerrainOf(
  LakeWater water, {
  required TileBytesReader readTile,
  required TileBytesRejected rejectTile,
});
```

- [ ] **Step 1: Write the failing tests for `TerrainWorld`**

In `test/features/lake_map/domain/terrain/terrain_world_test.dart`:

```dart
TerrainWorld world({int rootZoom = 10, int maxZoom = 17, int fineLevels = 2}) =>
    TerrainWorld(
      revision: 'r1',
      bounds: const LakeBbox(west: 8.4, south: 47.2, east: 8.9, north: 47.4),
      waterLevelM: 406,
      rootZoom: rootZoom,
      maxZoom: maxZoom,
      fineLevels: fineLevels,
      openTiles: () => throw UnimplementedError(),
    );

test('its roots are the tiles covering its box at the root zoom', () {
  expect(world().roots, tilesCovering(8.4, 47.2, 8.9, 47.4, 10));
  expect(world().roots, isNotEmpty);
});

test('a finest zoom below the root zoom is refused', () {
  expect(() => world(rootZoom: 12, maxZoom: 11), throwsAssertionError);
});

test('negative virtual levels are refused', () {
  expect(() => world(fineLevels: -1), throwsAssertionError);
});
```

- [ ] **Step 2: Write the failing tests for `lakeTerrainOf`**

In `test/features/lake_map/presentation/render/lake_terrain_world_test.dart`, with `lakeWater()` from `../lake_map_fixtures.dart` and the `good` and `bad` byte fixtures built as `archive_tile_decoder_test.dart` builds them:

```dart
test('a lake becomes a terrain with its own box, level and zoom range', () {
  final water = lakeWater();
  final terrain = lakeTerrainOf(
    water,
    readTile: (z, x, y) async => null,
    rejectTile: (z, x, y) async {},
  );
  expect(terrain.revision, LakePackCoverage.revisionOf(water));
  expect(terrain.bounds, water.bbox);
  expect(terrain.waterLevelM, water.waterLevelM);
  expect(terrain.rootZoom, water.minZoom);
  expect(terrain.maxZoom, water.maxZoom);
  expect(terrain.fineLevels, 2);
});

test('its tile source reads the lake through the given reader', () async {
  final asked = <String>[];
  final terrain = lakeTerrainOf(
    lakeWater(),
    readTile: (z, x, y) async {
      asked.add('$z/$x/$y');
      return good;
    },
    rejectTile: (z, x, y) async {},
  );
  final TerrainTileSource source = terrain.openTiles();
  expect(await source.decode(const TileId(12, 1, 2)), isNotNull);
  expect(asked, ['12/1/2']);
});

test('damaged bytes are reported to the rejecter and the read fails', () async {
  final rejected = <String>[];
  final source = lakeTerrainOf(
    lakeWater(),
    readTile: (z, x, y) async => bad,
    rejectTile: (z, x, y) async => rejected.add('$z/$x/$y'),
  ).openTiles();
  await expectLater(source.decode(const TileId(12, 1, 2)), throwsStateError);
  expect(rejected, ['12/1/2']);
});

test('every view gets a tile source of its own', () {
  final terrain = lakeTerrainOf(
    lakeWater(),
    readTile: (z, x, y) async => null,
    rejectTile: (z, x, y) async {},
  );
  expect(terrain.openTiles(), isNot(same(terrain.openTiles())));
});
```

The two decoding tests need `TestWidgetsFlutterBinding.ensureInitialized()` and run their awaits as `archive_tile_decoder_test.dart` does.

- [ ] **Step 3: Run both test files to verify they fail**

Run: `flutter test test/features/lake_map/domain/terrain/terrain_world_test.dart test/features/lake_map/presentation/render/lake_terrain_world_test.dart`
Expected: FAIL to compile, "terrain_world.dart" and "lake_terrain_world.dart" not found.

- [ ] **Step 4: Add `TerrainTileSource` and `TerrainWorld`**

`TerrainWorld` is a plain immutable class, not `Equatable`: it holds a closure, and hosts build a new one on every build. Its constructor asserts `rootZoom <= maxZoom` and `fineLevels >= 0`. `roots` returns `tilesCovering(bounds.west, bounds.south, bounds.east, bounds.north, rootZoom)`. Doc comment on the class: what each field is for, and that a view reads it once when it starts, so another terrain needs another view key.

- [ ] **Step 5: Make `ArchiveTileDecoder` a `TerrainTileSource` and add `lakeTerrainOf`**

`class ArchiveTileDecoder implements TerrainTileSource`, with `@override` on `decode` and `clear`. `lakeTerrainOf` sets `revision` to `LakePackCoverage.revisionOf(water)` and `openTiles` to a closure that returns a new `ArchiveTileDecoder(readTile: readTile, rejectTile: rejectTile, maxZoom: water.maxZoom)`.

- [ ] **Step 6: Give `TerrainStreamer` a tile source**

Replace the constructor's `required TileBytesReader readTile` and `required TileBytesRejected rejectTile` with `required TerrainTileSource tiles`, and type the `_tiles` field as `TerrainTileSource`. The streamer no longer builds an `ArchiveTileDecoder`. In `lake_terrain_view.dart`, keep the view's public parameters for now and pass `tiles: ArchiveTileDecoder(readTile: widget.readTile, rejectTile: widget.rejectTile, maxZoom: water.maxZoom)` (Task 3 replaces this line).

- [ ] **Step 7: Run the tests to verify they pass**

Run: `flutter test test/features/lake_map/domain/terrain/terrain_world_test.dart test/features/lake_map/presentation/render/lake_terrain_world_test.dart test/features/lake_map/presentation/render/archive_tile_decoder_test.dart test/features/lake_map/presentation/render/terrain_streamer_test.dart`
Expected: PASS.

- [ ] **Step 8: Format, analyze, commit**

```bash
dart format . && flutter analyze
git add lib/features/lake_map/domain/terrain/terrain_tile_source.dart lib/features/lake_map/domain/terrain/terrain_world.dart lib/features/lake_map/presentation/render/lake_terrain_world.dart lib/features/lake_map/presentation/render/archive_tile_decoder.dart lib/features/lake_map/presentation/render/terrain_streamer.dart lib/features/lake_map/presentation/render/lake_terrain_view.dart test/features/lake_map/domain/terrain/terrain_world_test.dart test/features/lake_map/presentation/render/lake_terrain_world_test.dart
git commit -m "refactor(lake-map): read terrain tiles through a tile source"
```

---

### Task 3: The view takes a terrain

**Files:**
- Modify: `lib/features/lake_map/presentation/render/lake_terrain_view.dart` (constructor `:73-98`, fields `:99-104`, `initState` `:218`, `_start` `:340-392`, `_refitStart` `:436`)
- Modify: `lib/features/lake_map/presentation/widgets/site_lake_scene.dart:186-190`
- Modify: `lib/features/lake_map/presentation/pages/lake_map_page.dart:248-255`
- Test: `test/features/lake_map/presentation/site_lake_scene_test.dart`
- Test: `test/features/lake_map/presentation/lake_map_page_test.dart`
- Test: `test/features/site_scape/presentation/site_terrain_pane_lake_test.dart`

**Interfaces:**
- Consumes: `TerrainWorld`, `lakeTerrainOf` from Task 2.
- Produces: `LakeTerrainView({required TerrainWorld terrain, required Future<TileMeshPool?> pool, required LakeMapControls controls, ...})`. The parameters `water`, `readTile` and `rejectTile` are gone; every other parameter is unchanged.

- [ ] **Step 1: Move the existing assertions to the terrain (they fail to compile until Step 3)**

Each test below reads the lake off the view today. Change only the lines named:

| File and line | Now | Becomes |
| --- | --- | --- |
| `site_lake_scene_test.dart:236`, `:248` | `view(tester).water.waterLevelM` | `view(tester).terrain.waterLevelM` |
| `site_lake_scene_test.dart:281` | `expect(view(tester).water, copy)` | `expect(view(tester).terrain.revision, LakePackCoverage.revisionOf(copy))` and `expect(view(tester).terrain.bounds, copy.bbox)` |
| `site_lake_scene_test.dart:543` | `await view(tester).rejectTile(12, 1, 2)` | `await expectLater(view(tester).terrain.openTiles().decode(const TileId(12, 1, 2)), throwsStateError)` |
| `lake_map_page_test.dart:208`, `:226` | `view(tester).water.waterLevelM` | `view(tester).terrain.waterLevelM` |
| `lake_map_page_test.dart:251` | `expect(view(tester).water, copy)` | the same two expectations as `site_lake_scene_test.dart:281` |
| `lake_map_page_test.dart:264` | `view(tester).water.asset.sha256, 'a' * 64` | `view(tester).terrain.revision, startsWith('a' * 12)` |
| `site_terrain_pane_lake_test.dart:277` | `now.water.asset.sha256, 'c' * 64` | `now.terrain.revision, startsWith('c' * 12)` |

The damaged-tile test keeps its cache assertions: the one byte it cached does not decode, so the terrain's own source drops it, which is what the test is about.

- [ ] **Step 2: Add the test for a rebuilt host**

In `site_lake_scene_test.dart`, beside the test at `:318` that already compares view states:

```dart
testWidgets('a rebuild hands the view a new terrain and keeps the view', (
  tester,
) async {
  await pumpScene(tester);
  final state = tester.state(find.byType(LakeTerrainView));
  final before = view(tester).terrain;
  // Any rebuild of the host: it builds the description anew each time.
  tester.element(find.byType(SiteLakeScene)).markNeedsBuild();
  await tester.pump();
  expect(view(tester).terrain, isNot(same(before)));
  expect(view(tester).terrain.revision, before.revision);
  expect(tester.state(find.byType(LakeTerrainView)), same(state));
});
```

- [ ] **Step 3: Run the three test files to verify they fail**

Run: `flutter test test/features/lake_map/presentation/site_lake_scene_test.dart test/features/lake_map/presentation/lake_map_page_test.dart test/features/site_scape/presentation/site_terrain_pane_lake_test.dart`
Expected: FAIL to compile, "The getter 'terrain' isn't defined for the type 'LakeTerrainView'".

- [ ] **Step 4: Change `LakeTerrainView`**

Replace `water`, `readTile` and `rejectTile` with `required this.terrain` (`final TerrainWorld terrain;`). Inside the state, every `widget.water.bbox` becomes `widget.terrain.bounds`; the selector takes `roots: terrain.roots`, `maxZoom: terrain.maxZoom`, `fineLevels: terrain.fineLevels`; the streamer takes `tiles: terrain.openTiles()` and `waterLevel: terrain.waterLevelM`. The class doc comment stops saying "one lake of the lake pack" and says what the view reads from its terrain and that it reads it once, at start. `didUpdateWidget` gains nothing: a changed terrain without a changed key is ignored, as a changed `water` is today.

- [ ] **Step 5: Change the two hosts**

In `site_lake_scene.dart` and `lake_map_page.dart`, the three arguments `water: read`, `readTile: ...` and `rejectTile: ...` become one:

```dart
terrain: lakeTerrainOf(
  read,
  readTile: (z, x, y) => repository.tile(read, z, x, y),
  rejectTile: (z, x, y) => repository.forget(read, z, x, y),
),
```

The `ValueKey` of each view is unchanged.

- [ ] **Step 6: Run the tests to verify they pass**

Run: `flutter test test/features/lake_map/presentation/site_lake_scene_test.dart test/features/lake_map/presentation/lake_map_page_test.dart test/features/site_scape/presentation/site_terrain_pane_lake_test.dart test/features/site_scape/presentation/lake_position_pane_test.dart`
Expected: PASS. `lake_position_pane_test.dart` reads the view but not its lake; it is run because its host builds the same scene.

- [ ] **Step 7: Check that no caller is left**

Run: `git grep -nE "readTile:|rejectTile:|\.water\b" -- lib/features/lake_map/presentation/render lib/features/lake_map/presentation/widgets/site_lake_scene.dart lib/features/lake_map/presentation/pages/lake_map_page.dart`
Expected: matches only inside `lake_terrain_world.dart`, `archive_tile_decoder.dart` and the two `lakeTerrainOf(` calls.

- [ ] **Step 8: Format, analyze, commit**

```bash
dart format . && flutter analyze
git add lib/features/lake_map/presentation/render/lake_terrain_view.dart lib/features/lake_map/presentation/widgets/site_lake_scene.dart lib/features/lake_map/presentation/pages/lake_map_page.dart test/features/lake_map/presentation/site_lake_scene_test.dart test/features/lake_map/presentation/lake_map_page_test.dart test/features/site_scape/presentation/site_terrain_pane_lake_test.dart
git commit -m "refactor(lake-map): draw the lake view from a terrain description"
```

---

### Task 4: Hand over

**Files:**
- No source changes.

- [ ] **Step 1: Confirm the size limits held**

Run: `wc -l lib/features/lake_map/presentation/render/terrain_streamer.dart lib/features/lake_map/presentation/render/lake_terrain_view.dart`
Expected: the streamer at or under 795 lines, the view under 800.

- [ ] **Step 2: Stop before anything leaves this machine**

Do not push and do not open a pull request. Report to the maintainer:

- the two commits and the test files run, with their results;
- that this pull request touches `lib/**/presentation/` with nothing visible changed, so its description ticks "No visible UI change" and says why;
- that it needs an issue to link (`Refs #N`, since slice 1 does not resolve it), and none exists yet;
- that while #6217 is open, a pull request from this branch would carry the chain's commits, so it is best opened once the chain is on `main`.

---

## After the review

One fresh review of the two refactor commits found no defect in the production
code and led to these changes, made in a third commit:

- `TerrainWorld` throws an `ArgumentError` for a description that cannot be
  drawn, in every build mode. Task 2 specified asserts, which a release build
  drops. Its constructor is therefore not `const`.
- Both hosts build the description once per build (in `SiteLakeScene` it was
  built for every playback position) and key the view from
  `terrain.revision`. The keys' values are unchanged.
- The rebuild test counts renderer starts, since a view that started over in
  place keeps its state object. The offline-copy tests vary and assert the
  root zoom. A new test pins that a lake's finest tiles are read once.
- The doc comments no longer say the view reads its terrain once: it reads
  the box whenever it refits the start pose, as it read the lake's before.

Carried into the slice 2 plan:

- `TerrainWorld` names its data (`revision`) but not its place; the hosts
  still add the lake's id to the view key themselves.
- `TerrainTileSource` has `clear()` and no way to close; a sea source may
  need one.
- `widget.terrain` is a `TerrainWorld` while the state's `_terrain` is the
  `TerrainStreamer`. Renaming the latter was left alone here, because it
  touches many lines of a file the open pull request chain is still editing.
