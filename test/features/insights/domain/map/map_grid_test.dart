import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/insights/domain/map/map_grid.dart';
import 'package:submersion/features/insights/domain/map/site_map_values.dart';

void main() {
  SiteMapAggregate site(
    String id,
    double lat,
    double lon, {
    int dives = 1,
    int seconds = 0,
  }) => SiteMapAggregate(
    siteId: id,
    name: id,
    latitude: lat,
    longitude: lon,
    values: SiteMapValues(diveCount: dives, runtimeSeconds: seconds),
  );

  test('the level is two finer than the whole zoom', () {
    for (final (zoom, level) in [
      (2.0, 4),
      (3.0, 5),
      (3.9, 5),
      (4.0, 6),
      (18.0, 20),
      (-1.0, 1),
      (-5.0, 0),
    ]) {
      expect(gridLevelForZoom(zoom), level, reason: '$zoom');
    }
  });

  group('the cell of a point', () {
    test('is the tile that holds it', () {
      expect(gridCellOf(0, 0, 1), (z: 1, x: 1, y: 1));
      expect(gridCellOf(10, -10, 1), (z: 1, x: 0, y: 0));
      // Bonaire, on the tile every web map has there.
      expect(gridCellOf(12.15, -68.28, 10), (z: 10, x: 317, y: 477));
    });

    test('at the poles, past the tile grid, is in its edge row', () {
      for (final lat in [85.0, 85.5, 89.9, 90.0]) {
        expect(gridCellOf(lat, 10, 4).y, 0, reason: '$lat');
      }
      for (final lat in [-85.0, -89.0, -90.0]) {
        expect(gridCellOf(lat, 10, 4).y, 15, reason: '$lat');
      }
    });

    test('at 180 east and 180 west is the same', () {
      expect(gridCellOf(0, 180, 5), gridCellOf(0, -180, 5));
      expect(gridCellOf(0, 179.99, 5).x, 31);
    });

    test('splits into four as the level changes', () {
      for (final (lat, lon) in [
        (12.15, -68.28),
        (-33.9, 151.2),
        (70.0, 20.0),
      ]) {
        final parent = gridCellOf(lat, lon, 8);
        final child = gridCellOf(lat, lon, 9);
        expect((child.x ~/ 2, child.y ~/ 2), (parent.x, parent.y));
      }
    });
  });

  group('binning', () {
    final sites = [
      site('a', 12.15, -68.28, dives: 5, seconds: 100),
      site('b', 12.16, -68.29, dives: 3, seconds: 50),
      site('c', 12.9, -60, dives: 2),
      site('pole', 89, 0),
      site('line', 1, 180),
    ];

    test("a cell holds its sites' values together", () {
      final cells = binSites(sites, 8);
      final home = cells[gridCellOf(12.15, -68.28, 8)]!;
      expect(home.siteIds, ['a', 'b']);
      expect(home.values.diveCount, 8);
      expect(home.values.runtimeSeconds, 150);
    });

    test('no dive is lost or counted twice, at any level', () {
      for (final level in [0, 1, 4, 8, 20]) {
        final cells = binSites(sites, level);
        expect(
          cells.values.fold(0, (n, c) => n + c.values.diveCount),
          12,
          reason: 'level $level',
        );
      }
      expect(binSites(sites, 0), hasLength(1));
    });

    test('a site with no dives makes no cell', () {
      expect(binSites([site('x', 1, 1, dives: 0)], 4), isEmpty);
    });
  });

  test('a cell is worth its dives, its time or its sites', () {
    final cell = binSites([
      site('a', 1, 1, dives: 5, seconds: 3600),
      site('b', 1, 1, dives: 2),
    ], 3).values.single;
    expect(gridValue(cell, MapGridShow.dives), 7);
    expect(gridValue(cell, MapGridShow.time), 3600);
    expect(gridValue(cell, MapGridShow.sites), 2);
  });

  test('an id names one cell, and anything else names none', () {
    const key = (z: 10, x: 317, y: 477);
    expect(gridCellId(key), '10/317/477');
    expect(parseGridCellId('10/317/477'), key);
    for (final bad in ['', '10/317', '10/a/477', '10/317/477/1', 'site-1']) {
      expect(parseGridCellId(bad), isNull, reason: bad);
    }
  });
}
