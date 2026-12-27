import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/bathymetry/data/bathymetry_repository.dart';
import 'package:submersion/features/bathymetry/domain/bathymetry_grid.dart';
import 'package:submersion/features/bathymetry/domain/depth_lattice.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/data/sea_terrain.dart';
import 'package:submersion/features/lake_map/domain/terrain/sea/sea_squares.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_world.dart';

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
    final b = terrain.bounds;
    expect((b.south + b.north) / 2, closeTo(centre.latitude, 1e-9));
    expect((b.west + b.east) / 2, closeTo(centre.longitude, 1e-9));
    expect((b.north - b.south) * 111320, closeTo(8000, 1));
    expect(
      (b.east - b.west) * 111320 * cos(centre.latitude * pi / 180),
      closeTo(8000, 1),
    );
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
