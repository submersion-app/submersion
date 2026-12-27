import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/bathymetry/data/bathymetry_repository.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/bathymetry/domain/depth_lattice.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/data/sea_terrain.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_squares.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_world.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

import '../domain/terrain/sea/sea_fixtures.dart';

const place = GeoPoint(10.013, 20.017);

Future<SeaSquareAnswer> noWater(SeaCell _) async => dry;

void main() {
  test('a place at sea is a terrain around its own square', () {
    final terrain = seaTerrainOf(place, load: noWater);
    final centre = BathymetryRepository.cellPoint(
      BathymetryRepository.quantize(place),
    );
    expect(terrain.id, startsWith('sea:'));
    expect(terrain.revision, BathymetryRepository.keyFor(centre));
    expect(terrain.waterLevelM, 0);
    expect(terrain.rootZoom, 13);
    expect(terrain.maxZoom, 14);
    expect(terrain.fineLevels, 0);
    // The finest zoom can be raised (sharper patches will).
    expect(seaTerrainOf(place, load: noWater, maxZoom: 16).maxZoom, 16);
    final b = terrain.bounds;
    expect((b.south + b.north) / 2, closeTo(centre.latitude, 1e-9));
    expect((b.west + b.east) / 2, closeTo(centre.longitude, 1e-9));
    expect((b.north - b.south) * 111320, closeTo(8000, 1));
    expect(
      (b.east - b.west) * 111320 * cos(centre.latitude * pi / 180),
      closeTo(8000, 1),
    );
  });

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
    final north = seaTerrainOf(const GeoPoint(69.65, 18.95), load: noWater);
    expect(north.rootZoom, 12);
    expect(north.maxZoom, 13);
    final tiles = north.openTiles();
    expect(tiles.roots.length, lessThanOrEqualTo(16));
    expect(tiles.roots.every((id) => id.z == 12), isTrue);
    tiles.close();
  });

  test('two places in one cell are one terrain, and another cell is '
      'another', () {
    TerrainWorld at(GeoPoint p) => seaTerrainOf(p, load: noWater);
    const here = GeoPoint(10.011, 20.011);
    expect(at(here).id, at(const GeoPoint(10.019, 20.019)).id);
    expect(at(here).revision, at(const GeoPoint(10.019, 20.019)).revision);
    expect(at(here).id, isNot(at(const GeoPoint(10.031, 20.011)).id));
    expect(at(here).id, isNot(at(const GeoPoint(10.011, 20.031)).id));
  });

  test('every view opens tiles of its own, asking for the own square', () {
    final asked = <SeaCell>[];
    final terrain = seaTerrainOf(
      place,
      load: (cell) async {
        asked.add(cell);
        return dry;
      },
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
