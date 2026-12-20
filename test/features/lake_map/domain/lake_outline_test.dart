import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_outline.dart';

/// A 0.1 x 0.1 degree square lake at 47 N with a square island in the
/// middle, and a second, separate basin to the east.
String _collection() => jsonEncode({
  'type': 'FeatureCollection',
  'features': [
    {
      'type': 'Feature',
      'id': 'ch-test',
      'properties': {'name': 'Testsee'},
      'geometry': {
        'type': 'MultiPolygon',
        'coordinates': [
          [
            [
              [9.0, 47.0],
              [9.1, 47.0],
              [9.1, 47.1],
              [9.0, 47.1],
              [9.0, 47.0],
            ],
            [
              [9.04, 47.04],
              [9.06, 47.04],
              [9.06, 47.06],
              [9.04, 47.06],
              [9.04, 47.04],
            ],
          ],
          [
            [
              [9.2, 47.0],
              [9.3, 47.0],
              [9.3, 47.1],
              [9.2, 47.1],
              [9.2, 47.0],
            ],
          ],
        ],
      },
    },
    {
      'type': 'Feature',
      'id': 'ch-single',
      'properties': {'name': 'Polygonsee'},
      'geometry': {
        'type': 'Polygon',
        'coordinates': [
          [
            [8.0, 46.0],
            [8.1, 46.0],
            [8.1, 46.1],
            [8.0, 46.0],
          ],
        ],
      },
    },
  ],
});

void main() {
  late List<LakeOutline> outlines;
  late LakeOutline lake;

  setUp(() {
    outlines = LakeOutline.parseCollection(_collection());
    lake = outlines.first;
  });

  test('reads both features, MultiPolygon and Polygon', () {
    expect(outlines.map((o) => o.waterId), ['ch-test', 'ch-single']);
    expect(lake.name, 'Testsee');
    expect(lake.polygons, hasLength(2));
    expect(lake.polygons.first.holes, hasLength(1));
    expect(outlines.last.polygons.single.outer, hasLength(4));
  });

  test('inside, in the second basin, on the island, outside', () {
    expect(lake.contains(const GeoPoint(47.02, 9.02)), isTrue);
    expect(lake.contains(const GeoPoint(47.05, 9.25)), isTrue);
    expect(lake.contains(const GeoPoint(47.05, 9.05)), isFalse); // island
    expect(lake.contains(const GeoPoint(47.05, 9.15)), isFalse); // between
    expect(lake.contains(const GeoPoint(46.9, 9.05)), isFalse);
  });

  test('distance to the shore in metres', () {
    // 0.001 degree of latitude is about 111 m.
    final d = lake.distanceToEdgeMeters(const GeoPoint(46.999, 9.05));
    expect(d, closeTo(111, 2));
    // On the island, the nearest shore is the island's, east or west of
    // the centre: 0.01 degree of longitude at 47 N is about 758 m.
    final island = lake.distanceToEdgeMeters(const GeoPoint(47.05, 9.05));
    expect(island, closeTo(0.01 * 111195 * math.cos(47 * math.pi / 180), 5));
  });

  test('bounds cover every polygon', () {
    expect(lake.bounds.west, 9.0);
    expect(lake.bounds.east, 9.3);
    expect(lake.bounds.south, 47.0);
    expect(lake.bounds.north, 47.1);
  });

  group('malformed input', () {
    Matcher fails() => throwsA(isA<LakeOutlineException>());

    test('not JSON', () {
      expect(() => LakeOutline.parseCollection('nope'), fails());
    });

    test('not a FeatureCollection', () {
      expect(
        () => LakeOutline.parseCollection(jsonEncode({'type': 'Feature'})),
        fails(),
      );
    });

    test('a ring with fewer than four points', () {
      final json = jsonEncode({
        'type': 'FeatureCollection',
        'features': [
          {
            'type': 'Feature',
            'id': 'ch-x',
            'properties': {'name': 'X'},
            'geometry': {
              'type': 'Polygon',
              'coordinates': [
                [
                  [8.0, 46.0],
                  [8.1, 46.0],
                  [8.0, 46.0],
                ],
              ],
            },
          },
        ],
      });
      expect(() => LakeOutline.parseCollection(json), fails());
    });

    test('a coordinate out of range', () {
      final json = jsonEncode({
        'type': 'FeatureCollection',
        'features': [
          {
            'type': 'Feature',
            'id': 'ch-x',
            'properties': {'name': 'X'},
            'geometry': {
              'type': 'Polygon',
              'coordinates': [
                [
                  [8.0, 46.0],
                  [8.1, 95.0],
                  [8.1, 46.1],
                  [8.0, 46.0],
                ],
              ],
            },
          },
        ],
      });
      expect(() => LakeOutline.parseCollection(json), fails());
    });
  });

  group('a ring that encloses no area', () {
    // Its edges would count as a shore, so a dive site within the tolerance
    // of it would be put in a lake with no water. It is left out, and the
    // rest of the file, the other lakes included, still loads.
    final good = {
      'type': 'Feature',
      'id': 'ch-good',
      'properties': {'name': 'Good'},
      'geometry': {
        'type': 'Polygon',
        'coordinates': [
          [
            [8.0, 46.0],
            [8.1, 46.0],
            [8.1, 46.1],
            [8.0, 46.0],
          ],
        ],
      },
    };

    String collection(Map<String, Object?> geometry) => jsonEncode({
      'type': 'FeatureCollection',
      'features': [
        {
          'type': 'Feature',
          'id': 'ch-flat',
          'properties': {'name': 'Flat'},
          'geometry': geometry,
        },
        good,
      ],
    });

    String polygon(List<List<double>> ring) => collection({
      'type': 'Polygon',
      'coordinates': [ring],
    });

    List<String> ids(String json) => [
      for (final o in LakeOutline.parseCollection(json)) o.waterId,
    ];

    test('one point repeated', () {
      final json = polygon([
        [9.0, 47.0],
        [9.0, 47.0],
        [9.0, 47.0],
        [9.0, 47.0],
      ]);
      expect(ids(json), ['ch-good']);
    });

    test('two points back and forth', () {
      final json = polygon([
        [9.0, 47.0],
        [9.1, 47.0],
        [9.0, 47.0],
        [9.1, 47.0],
      ]);
      expect(ids(json), ['ch-good']);
    });

    test('points along a parallel', () {
      final json = polygon([
        [9.0, 47.0],
        [9.1, 47.0],
        [9.2, 47.0],
        [9.0, 47.0],
      ]);
      expect(ids(json), ['ch-good']);
    });

    test('points along a diagonal, despite rounding', () {
      // 9.1 - 9.0 and 47.2 - 47.0 are not exact in binary, so the cross
      // product of these collinear points is not exactly zero.
      final json = polygon([
        [9.0, 47.0],
        [9.1, 47.1],
        [9.2, 47.2],
        [9.0, 47.0],
      ]);
      expect(ids(json), ['ch-good']);
    });

    test('a hole is left out, its lake kept', () {
      final json = collection({
        'type': 'Polygon',
        'coordinates': [
          [
            [9.0, 47.0],
            [9.1, 47.0],
            [9.1, 47.1],
            [9.0, 47.0],
          ],
          [
            [9.05, 47.02],
            [9.05, 47.02],
            [9.05, 47.02],
            [9.05, 47.02],
          ],
        ],
      });
      final flat = LakeOutline.parseCollection(json).first;
      expect(flat.waterId, 'ch-flat');
      expect(flat.polygons.single.holes, isEmpty);
      // The flat island is not a shore: a point next to it is far from one.
      expect(
        flat.distanceToEdgeMeters(const GeoPoint(47.0201, 9.05)),
        greaterThan(1000),
      );
    });

    test('a polygon of a MultiPolygon is left out, the others kept', () {
      final json = collection({
        'type': 'MultiPolygon',
        'coordinates': [
          [
            [
              [9.0, 47.0],
              [9.1, 47.0],
              [9.0, 47.0],
              [9.1, 47.0],
            ],
          ],
          [
            [
              [9.2, 47.0],
              [9.3, 47.0],
              [9.3, 47.1],
              [9.2, 47.0],
            ],
          ],
        ],
      });
      final flat = LakeOutline.parseCollection(json).first;
      expect(flat.waterId, 'ch-flat');
      expect(flat.polygons, hasLength(1));
      expect(flat.bounds.west, 9.2);
    });

    test('a bad coordinate in such a ring is still malformed', () {
      final json = polygon([
        [9.0, 47.0],
        [9.0, 95.0],
        [9.0, 47.0],
        [9.0, 47.0],
      ]);
      expect(
        () => LakeOutline.parseCollection(json),
        throwsA(isA<LakeOutlineException>()),
      );
    });

    test('a thin but real lake still parses', () {
      // 10 m wide and 10 km long: a narrow lake, not a line.
      final json = polygon([
        [9.0, 47.0],
        [9.13, 47.0],
        [9.13, 47.00009],
        [9.0, 47.00009],
        [9.0, 47.0],
      ]);
      expect(ids(json), ['ch-flat', 'ch-good']);
    });
  });

  test('a ring that is not closed is closed', () {
    final json = jsonEncode({
      'type': 'FeatureCollection',
      'features': [
        {
          'type': 'Feature',
          'id': 'ch-open',
          'properties': {'name': 'Open'},
          'geometry': {
            'type': 'Polygon',
            'coordinates': [
              [
                [9.0, 47.0],
                [9.1, 47.0],
                [9.1, 47.1],
                [9.0, 47.1],
              ],
            ],
          },
        },
      ],
    });
    final outline = LakeOutline.parseCollection(json).single;
    expect(outline.polygons.single.outer, hasLength(5));
    // Just west of the closing edge (9.0, 47.1 -> 9.0, 47.0): about 76 m.
    final d = outline.distanceToEdgeMeters(const GeoPoint(47.05, 8.999));
    expect(d, closeTo(76, 2));
  });

  test('duplicate outline ids are malformed', () {
    final feature = {
      'type': 'Feature',
      'id': 'ch-dup',
      'properties': {'name': 'Dup'},
      'geometry': {
        'type': 'Polygon',
        'coordinates': [
          [
            [9.0, 47.0],
            [9.1, 47.0],
            [9.1, 47.1],
            [9.0, 47.0],
          ],
        ],
      },
    };
    expect(
      () => LakeOutline.parseCollection(
        jsonEncode({
          'type': 'FeatureCollection',
          'features': [feature, feature],
        }),
      ),
      throwsA(isA<LakeOutlineException>()),
    );
  });
}
