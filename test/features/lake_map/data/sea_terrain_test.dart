import 'dart:async';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/bathymetry/data/bathymetry_repository.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/bathymetry/domain/depth_lattice.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/data/sea_terrain.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_grid.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_patches.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_squares.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_lod_selector.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_world.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

import '../domain/terrain/sea/sea_fixtures.dart';

const place = GeoPoint(10.013, 20.017);

Future<SeaSquareAnswer> noWater(SeaCell _) async => dry;

Future<SeaSquareAnswer> noPatch(GeoPoint _, SeaPatchStage _) async => dry;

void main() {
  test('a place at sea is a terrain around its own square', () {
    final terrain = seaTerrainOf(place, load: noWater, loadPatch: noPatch);
    final centre = BathymetryRepository.cellPoint(
      BathymetryRepository.quantize(place),
    );
    expect(terrain.id, startsWith('sea:'));
    expect(terrain.revision, '${BathymetryRepository.keyFor(centre)}#0');
    expect(terrain.waterLevelM, 0);
    expect(terrain.rootZoom, 13);
    // Five levels below the roots: as fine as a pack lake's finest virtual
    // level. How far a tile is really split is the grids' to say.
    expect(terrain.maxZoom, 18);
    expect(terrain.fineLevels, 0);
  });

  test('the camera may roam 30 km from the place, around the place '
      'itself', () {
    final terrain = seaTerrainOf(place, load: noWater, loadPatch: noPatch);
    final b = terrain.bounds;
    expect((b.south + b.north) / 2, closeTo(place.latitude, 1e-9));
    expect((b.west + b.east) / 2, closeTo(place.longitude, 1e-9));
    expect((b.north - b.south) * 111320, closeTo(60000, 1));
    expect(
      (b.east - b.west) * 111320 * cos(place.latitude * pi / 180),
      closeTo(60000, 1),
    );
    expect(kSeaRoamMeters, 30000);
    // And no higher than a lake's camera at the least: from further up the
    // squares held around the look point would be a speck.
    expect(terrain.ceilingM, 15000);
    // The roots still lie under the own square, not under all that room.
    final tiles = terrain.openTiles();
    expect(tiles.roots.length, lessThanOrEqualTo(9));
    tiles.close();
  });

  test(
    'a grid already held for a cell is used without asking for it',
    () async {
      final g = grid(south: 10, west: 20, depth: (_, _) => 3);
      var asks = 0;
      final load = seaSquareLoader(
        getGrid: (_) async {
          asks++;
          return null;
        },
        hasCachedAnswer: (_) async => true,
        held: (cell) => cell == (lat: 10.0, lon: 20.0) ? g : null,
      );
      expect((await load((lat: 10.0, lon: 20.0))).grid, same(g));
      expect(asks, 0);
      await load((lat: 10.06, lon: 20.0));
      expect(asks, 1);
    },
  );

  test('the roots are as coarse as a step of the depth lattice allows', () {
    // A tile shrinks with the cosine of the latitude. Held at zoom 13
    // everywhere, a view at 70 degrees north would hold some 350 roots
    // after one growth, more than a phone's whole tile budget.
    expect(seaRootZoomAt(0), 13);
    expect(seaRootZoomAt(-30), 13);
    expect(seaRootZoomAt(45), 13);
    expect(seaRootZoomAt(48), 12);
    expect(seaRootZoomAt(59), 12);
    expect(seaRootZoomAt(-70), 12);
    expect(seaRootZoomAt(72), 11);
    expect(seaRootZoomAt(78), 11);
    expect(seaRootZoomAt(90), 8);
    for (var lat = -84.0; lat <= 84; lat += 0.5) {
      final z = seaRootZoomAt(lat);
      final ground = 2 * kOrigin * cos(lat * pi / 180) / (1 << z);
      expect(ground, lessThanOrEqualTo(6680), reason: 'at $lat');
      expect(ground, greaterThan(3339), reason: 'at $lat');
    }
    final north = seaTerrainOf(
      const GeoPoint(69.65, 18.95),
      load: noWater,
      loadPatch: noPatch,
    );
    expect(north.rootZoom, 12);
    expect(north.maxZoom, 17);
    final tiles = north.openTiles();
    expect(tiles.roots.length, lessThanOrEqualTo(16));
    expect(tiles.roots.every((id) => id.z == 12), isTrue);
    tiles.close();
  });

  test('a terrain is named by its place, since a patch is the place\'s '
      'own', () {
    TerrainWorld at(GeoPoint p) =>
        seaTerrainOf(p, load: noWater, loadPatch: noPatch);
    const here = GeoPoint(10.011, 20.011), near = GeoPoint(10.019, 20.019);
    expect(at(here).id, isNot(at(near).id));
    expect(at(here).id, at(here).id);
    expect(at(here).id, startsWith('sea:'));
    expect(
      at(here).revision,
      at(near).revision,
      reason: 'one square under both',
    );
  });

  test('the patch stages are the seascape\'s, widest first', () {
    expect(seaPatchStages(), const [
      SeaPatchStage(spanMeters: 6000, maxCells: 120),
      SeaPatchStage(spanMeters: 4000, maxCells: 120),
      SeaPatchStage(spanMeters: 1000, maxCells: 600),
    ]);
    expect(kSeaSharperSources, {'noaa_dem', 'swissbathy3d'});
  });

  test('patches sharpen the fine sources and the lake pack, no other', () {
    expect(seaSourceSharpens('noaa_dem'), isTrue);
    expect(seaSourceSharpens('swissbathy3d'), isTrue);
    // A place beside a pack lake, past its shore tolerance, has its square
    // from the pack, which serves finer cells for a smaller span.
    expect(seaSourceSharpens('lakepack:swisstopo:zurichsee:abc123'), isTrue);
    for (final coarse in ['gmrt', 'emodnet', 'etopo2022', 'lakepack', '']) {
      expect(seaSourceSharpens(coarse), isFalse, reason: coarse);
    }
  });

  test('a place whose room crosses the antimeridian or leaves the depth '
      'lattice has no sea terrain', () {
    expect(seaTerrainReaches(const GeoPoint(12.15, -68.3)), isTrue);
    // The lake renderer's tiles and its flat frame end at 180 degrees.
    expect(seaTerrainReaches(const GeoPoint(-16.8, 179.97)), isFalse);
    expect(seaTerrainReaches(const GeoPoint(-16.8, -179.97)), isFalse);
    // Nor may the lattice around a point looked at reach across: the room
    // is 30 km, a look goes 6 km beyond it and the lattice 0.3 degrees
    // around that, 0.65 degrees of longitude in all there.
    expect(seaTerrainReaches(const GeoPoint(-16.8, 179.7)), isFalse);
    expect(seaTerrainReaches(const GeoPoint(-16.8, -179.7)), isFalse);
    expect(seaTerrainReaches(const GeoPoint(-16.8, 179.3)), isTrue);
    // Past 90 degrees Web Mercator is no number, and the lattice ends at 84.
    expect(seaTerrainReaches(const GeoPoint(90, 0)), isFalse);
    expect(seaTerrainReaches(const GeoPoint(-84, 10)), isFalse);
    expect(seaTerrainReaches(const GeoPoint(83.5, 10)), isTrue);
    expect(seaTerrainReaches(const GeoPoint(double.nan, 10)), isFalse);
    expect(seaTerrainReaches(const GeoPoint(10, double.nan)), isFalse);
  });

  test('a base square is split one level at most, wherever it lies', () {
    // 8 km over 120 cells: 66.7 m. The deep levels are a patch's alone.
    for (var lat = -80.0; lat <= 80; lat += 2.5) {
      final finest = seaZoomForCells(8000 / 120, lat);
      expect(
        finest,
        inInclusiveRange(seaRootZoomAt(lat), seaRootZoomAt(lat) + 1),
        reason: 'at $lat',
      );
    }
  });

  test('the mesh a grid\'s finest zoom is sized for is the selector\'s', () {
    final selector = TerrainLodSelector(
      frame: LocalFrame(20, 10),
      roots: const [TileId(13, 0, 0)],
      maxZoom: 18,
    );
    expect(selector.resolution, kSeaMeshQuads);
  });

  test('the patch loader asks at the place itself, with the stage\'s span '
      'and cell cap', () async {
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
    final answer = await load(
      place,
      const SeaPatchStage(spanMeters: 1000, maxCells: 600),
    );
    expect(calls, [
      'grid 10.013,20.017 1000.0 600',
      'row 10.013,20.017 1000.0',
    ]);
    expect(answer.grid, isNull);
    expect(answer.settled, isTrue);
  });

  test(
    'the patch loader tells a cached patch from a provisional one',
    () async {
      final g = grid(south: 10, west: 20, depth: (_, _) => 3);
      for (final row in [true, false]) {
        final answer = await seaPatchLoader(
          getGridForSpan: (c, span, {maxDim}) async => g,
          hasCachedAnswer: (c, {spanMeters}) async => row,
        )(place, const SeaPatchStage(spanMeters: 4000, maxCells: 120));
        expect(answer.grid, same(g));
        expect(answer.settled, row);
      }
    },
  );

  test('a view asks for a patch through the terrain\'s loader, at its '
      'place', () {
    fakeAsync((async) {
      final asked = <(GeoPoint, SeaPatchStage)>[];
      final terrain = seaTerrainOf(
        place,
        load: (cell) async => SeaSquareAnswer(
          grid(
            south: 9.98,
            west: 19.98,
            rows: 80,
            cols: 80,
            depth: (_, _) => 20,
            sourceId: 'noaa_dem',
          ),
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
        tiles.lookAt(
          latitude: place.latitude,
          longitude: place.longitude,
          rangeMeters: 300,
        );
      }
      async.elapse(const Duration(seconds: 1));
      // The narrowest first; nothing came of it, nor of the wider ones
      // tried in its place.
      expect(asked, [
        (place, const SeaPatchStage(spanMeters: 1000, maxCells: 600)),
        (place, const SeaPatchStage(spanMeters: 4000, maxCells: 120)),
        (place, const SeaPatchStage(spanMeters: 6000, maxCells: 120)),
      ]);
      tiles.close();
    });
  });

  test('every view opens tiles of its own, asking for the own square', () {
    final asked = <SeaCell>[];
    final terrain = seaTerrainOf(
      place,
      load: (cell) async {
        asked.add(cell);
        return dry;
      },
      loadPatch: noPatch,
    );
    final a = terrain.openTiles(), b = terrain.openTiles();
    expect(a, isNot(same(b)));
    final cell = BathymetryRepository.quantize(place);
    expect(asked, [cell, cell]);
    expect(a.roots, isNotEmpty);
    expect(a.roots.every((id) => id.z == 13), isTrue);
    a.close();
    b.close();
  });

  test('the lattice around a point is the 2D layer\'s, nearest first, '
      'sixteen at most', () {
    final cells = seaLatticeAround(10.02, 20.02);
    expect(cells.length, kDepthMaxSquares);
    expect(cells.toSet().length, cells.length);
    for (final c in cells) {
      // Lattice rows lie 0.06 degrees apart, and every square is a cache
      // cell.
      expect((c.lat / 0.06 - (c.lat / 0.06).round()).abs(), lessThan(1e-6));
      expect(
        BathymetryRepository.quantize(BathymetryRepository.cellPoint(c)),
        c,
      );
    }
    double far(SeaCell c) {
      final dLat = c.lat + 0.01 - 10.02;
      final dLon = (c.lon + 0.01 - 20.02) * cos(10.02 * pi / 180);
      return dLat * dLat + dLon * dLon;
    }

    expect(far(cells.first), lessThan(0.06 * 0.06));
    expect(far(cells.first), lessThan(far(cells.last)));
  });

  test('the lattice holds at the edges of the map', () {
    expect(seaLatticeAround(89.9, 179.99), isNotEmpty);
    expect(seaLatticeAround(-89.9, -179.99), isNotEmpty);
  });

  test('the lattice reaches across the antimeridian', () {
    // Taveuni straddles it.
    for (final lon in [179.97, -179.97]) {
      final cells = seaLatticeAround(-16.8, lon);
      expect(cells.length, kDepthMaxSquares);
      expect(cells.toSet().length, cells.length);
      expect(cells.where((c) => c.lon > 0), isNotEmpty, reason: 'at $lon');
      expect(cells.where((c) => c.lon < 0), isNotEmpty, reason: 'at $lon');
      // Nearest first, the line notwithstanding.
      double away(SeaCell c) {
        var d = (c.lon + 0.01 - lon).abs();
        if (d > 180) d = 360 - d;
        return d;
      }

      expect(away(cells.first), lessThan(0.1));
      expect(cells.every((c) => away(c) < 0.4), isTrue);
    }
  });

  test('the loader tells a cached answer from a provisional one and a '
      'failure', () async {
    final g = grid(south: 10, west: 20, depth: (_, _) => 3);
    SeaSquareLoader of(BathymetryGrid? grid, {required bool row}) =>
        seaSquareLoader(
          getGrid: (_) async => grid,
          hasCachedAnswer: (_) async => row,
        );
    const cell = (lat: 10.0, lon: 20.0);
    expect((await of(g, row: true)(cell)).settled, isTrue);
    expect((await of(g, row: false)(cell)).settled, isFalse);
    expect((await of(g, row: false)(cell)).grid, same(g));
    expect((await of(null, row: true)(cell)).settled, isTrue);
    expect((await of(null, row: true)(cell)).grid, isNull);
    expect((await of(null, row: false)(cell)).settled, isFalse);
  });

  test(
    'a provisional grid is resolved once for the life of the loader',
    () async {
      // The repository keeps no row for one, so every ask would be a full
      // resolve, at the very time a source is struggling. One loader serves
      // every view of a session, as the grid provider does for the seascape.
      final g = grid(south: 10, west: 20, depth: (_, _) => 3);
      var resolves = 0;
      final load = seaSquareLoader(
        getGrid: (_) async {
          resolves++;
          return g;
        },
        hasCachedAnswer: (_) async => false,
      );
      const cell = (lat: 10.0, lon: 20.0);
      final first = await load(cell), second = await load(cell);
      expect(resolves, 1);
      expect(second.grid, same(first.grid));
      expect(second.settled, isFalse);
      await load((lat: 10.06, lon: 20.0));
      expect(resolves, 2, reason: 'another square is another resolve');
    },
  );

  test('once the cache holds an answer, a remembered fallback gives way to '
      'it', () async {
    // The best source failed at first and a lesser one answered. A reload
    // of the map data has since reached the better one and stored it.
    final fallback = grid(south: 10, west: 20, depth: (_, _) => 3);
    final fresh = grid(south: 10, west: 20, depth: (_, _) => 7);
    var answer = fallback;
    var row = false;
    var asks = 0;
    final load = seaSquareLoader(
      getGrid: (_) async {
        asks++;
        return answer;
      },
      hasCachedAnswer: (_) async => row,
    );
    const cell = (lat: 10.0, lon: 20.0);
    expect((await load(cell)).grid, same(fallback));
    answer = fresh;
    row = true;
    final now = await load(cell);
    expect(now.grid, same(fresh));
    expect(now.settled, isTrue);
    // And the fallback is gone for good, should the row go again.
    row = false;
    asks = 0;
    expect((await load(cell)).grid, same(fresh));
    expect(asks, 1);
  });

  test('a grid held now comes before a remembered fallback', () async {
    // Whoever reads the cell's grid resolved it again, and still without
    // a row: the newer answer is the one to draw, and to remember.
    final fallback = grid(south: 10, west: 20, depth: (_, _) => 3);
    final newer = grid(south: 10, west: 20, depth: (_, _) => 5);
    BathymetryGrid? heldNow;
    var asks = 0;
    final load = seaSquareLoader(
      getGrid: (_) async {
        asks++;
        return fallback;
      },
      hasCachedAnswer: (_) async => false,
      held: (_) => heldNow,
    );
    const cell = (lat: 10.0, lon: 20.0);
    expect((await load(cell)).grid, same(fallback));
    heldNow = newer;
    final now = await load(cell);
    expect(now.grid, same(newer));
    expect(now.settled, isFalse);
    heldNow = null;
    expect((await load(cell)).grid, same(newer));
    expect(asks, 1, reason: 'resolved once, as before');
  });

  test('clearing the map data lets go of the remembered fallbacks', () async {
    final fallback = grid(south: 10, west: 20, depth: (_, _) => 3);
    final fresh = grid(south: 10, west: 20, depth: (_, _) => 7);
    var answer = fallback;
    var generation = 0;
    var asks = 0;
    final load = seaSquareLoader(
      getGrid: (_) async {
        asks++;
        return answer;
      },
      // Cleared, so there is no row: only the loader's memory holds it.
      hasCachedAnswer: (_) async => false,
      generation: () => generation,
    );
    const cell = (lat: 10.0, lon: 20.0);
    expect((await load(cell)).grid, same(fallback));
    expect((await load(cell)).grid, same(fallback));
    expect(asks, 1);
    // The diver clears the cache to have it read again: the better source
    // may answer now.
    answer = fresh;
    generation++;
    expect((await load(cell)).grid, same(fresh));
    expect(asks, 2);
  });

  test('a terrain built after the map data was cleared is another '
      'revision of its place', () {
    TerrainWorld built(int generation) => seaTerrainOf(
      place,
      load: noWater,
      loadPatch: noPatch,
      generation: generation,
    );
    expect(built(1).id, built(0).id);
    expect(built(1).revision, isNot(built(0).revision));
    expect(built(1).revision, built(1).revision);
  });

  test('a fallback read before the map data was cleared is not kept after '
      'it', () async {
    final stale = grid(south: 10, west: 20, depth: (_, _) => 3);
    final fresh = grid(south: 10, west: 20, depth: (_, _) => 7);
    var generation = 0;
    var asks = 0;
    final first = Completer<BathymetryGrid?>();
    final load = seaSquareLoader(
      getGrid: (_) {
        asks++;
        return asks == 1 ? first.future : Future.value(fresh);
      },
      hasCachedAnswer: (_) async => false,
      generation: () => generation,
    );
    const cell = (lat: 10.0, lon: 20.0);
    const other = (lat: 10.06, lon: 20.0);
    // Asked before the clear, answered after it.
    final early = load(cell);
    await pumpEventQueue();
    generation++;
    // Another request sees the clear and lets go of what was remembered.
    await load(other);
    first.complete(stale);
    // The early one reads again, from the cleared cache.
    expect((await early).grid, same(fresh));
    // And nothing from before the clear was put back.
    expect((await load(cell)).grid, same(fresh));
    expect(asks, 3, reason: 'the early square once more, then remembered');
  });

  test('the loader remembers neither a failure nor a cached answer', () async {
    final g = grid(south: 10, west: 20, depth: (_, _) => 3);
    var asks = 0;
    BathymetryGrid? answer;
    var row = false;
    final load = seaSquareLoader(
      getGrid: (_) async {
        asks++;
        return answer;
      },
      hasCachedAnswer: (_) async => row,
    );
    const cell = (lat: 10.0, lon: 20.0);
    await load(cell); // a failure
    await load(cell);
    expect(asks, 2);
    answer = g;
    row = true; // cached now: the repository answers without a request
    await load(cell);
    await load(cell);
    expect(asks, 4);
  });

  test('the loader keeps a limited number of provisional grids', () async {
    final g = grid(south: 10, west: 20, depth: (_, _) => 3);
    final resolved = <SeaCell>[];
    final load = seaSquareLoader(
      getGrid: (c) async {
        resolved.add(BathymetryRepository.quantize(c));
        return g;
      },
      hasCachedAnswer: (_) async => false,
    );
    SeaCell cell(int i) => (lat: 10.0 + i * 0.06, lon: 20.0);
    for (var i = 0; i <= kSeaProvisionalKept; i++) {
      await load(cell(i));
    }
    final before = resolved.length;
    await load(cell(kSeaProvisionalKept)); // the newest is kept
    expect(resolved.length, before);
    await load(cell(0)); // the oldest went
    expect(resolved.length, before + 1);
  });

  test('the loader asks at the centre of the cell', () async {
    final asked = <GeoPoint>[];
    await seaSquareLoader(
      getGrid: (c) async {
        asked.add(c);
        return null;
      },
      hasCachedAnswer: (c) async {
        asked.add(c);
        return true;
      },
    )((lat: 10.0, lon: 20.0));
    final centre = BathymetryRepository.cellPoint((lat: 10.0, lon: 20.0));
    expect(asked, [centre, centre]);
  });
}
