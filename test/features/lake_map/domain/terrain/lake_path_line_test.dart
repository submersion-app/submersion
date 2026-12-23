import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/domain/entities/lake_overlay.dart';
import 'package:submersion/features/lake_map/domain/terrain/lake_path_line.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

LakeLinePoint _at(double x, double depth, [double z = 0]) =>
    (x: x, y: -depth, z: z, depth: depth);

/// Distance of [p] from the nearest segment of [line].
double _offLine(LakeLinePoint p, List<LakeLinePoint> line) {
  var nearest = double.infinity;
  for (var i = 1; i < line.length; i++) {
    final a = line[i - 1], b = line[i];
    final d = [b.x - a.x, b.y - a.y, b.z - a.z];
    final v = [p.x - a.x, p.y - a.y, p.z - a.z];
    final length2 = d[0] * d[0] + d[1] * d[1] + d[2] * d[2];
    final t = length2 == 0
        ? 0.0
        : ((v[0] * d[0] + v[1] * d[1] + v[2] * d[2]) / length2).clamp(0, 1);
    var sum = 0.0;
    for (var k = 0; k < 3; k++) {
      sum += math.pow(v[k] - d[k] * t, 2);
    }
    nearest = math.min(nearest, math.sqrt(sum));
  }
  return nearest;
}

void main() {
  group('thinLine', () {
    List<LakeLinePoint> thin(
      List<LakeLinePoint> line, {
      double maxStretch = double.infinity,
      int maxPoints = 1000,
    }) => thinLine(
      line,
      tolerance: 0.2,
      maxStretch: maxStretch,
      maxPoints: maxPoints,
    );

    test('a straight stretch keeps its ends, a corner stays', () {
      final line = [
        for (var i = 0; i <= 50; i++) _at(i.toDouble(), 0),
        for (var i = 1; i <= 50; i++) _at(50, i.toDouble()),
      ];
      expect(thin(line), [_at(0, 0), _at(50, 0), _at(50, 50)]);
    });

    test('no sample is farther from the line than the tolerance', () {
      final line = [
        for (var i = 0; i < 3600; i++)
          _at(
            i * 0.4,
            20 + 8 * math.sin(i / 200) + 0.1 * math.sin(i * 1.7),
            30 * math.cos(i / 300),
          ),
      ];
      final thinned = thin(line);
      expect(thinned.length, lessThan(300));
      expect(thinned.first, line.first);
      expect(thinned.last, line.last);
      for (final p in line) {
        expect(_offLine(p, thinned), lessThanOrEqualTo(0.2 + 1e-9));
      }
    });

    test('a way out and back along the same line keeps its turn', () {
      final line = [
        for (var i = 0; i <= 30; i++) _at(i.toDouble(), 10),
        for (var i = 29; i >= 0; i--) _at(i.toDouble(), 10),
      ];
      expect(thin(line), [_at(0, 10), _at(30, 10), _at(0, 10)]);
    });

    test('a long straight stretch keeps samples along it', () {
      final line = [for (var i = 0; i <= 100; i++) _at(i.toDouble(), 5)];
      final thinned = thin(line, maxStretch: 10);
      expect(thinned.length, lessThan(20));
      for (var i = 1; i < thinned.length; i++) {
        expect(thinned[i].x - thinned[i - 1].x, lessThanOrEqualTo(10));
      }
    });

    test('over the limit the shape goes last', () {
      // A zigzag of 20 m, and small steps in between.
      final line = [
        for (var i = 0; i <= 400; i++)
          _at(
            i.toDouble(),
            (i ~/ 100).isEven ? (i % 100) / 5 : 20 - (i % 100) / 5,
            i.isEven ? 0.3 : 0,
          ),
      ];
      expect(thin(line).length, greaterThan(100));
      final five = thin(line, maxStretch: 10, maxPoints: 5);
      expect(five.length, 5);
      for (final (i, corner) in const [0, 100, 200, 300, 400].indexed) {
        expect(five[i].x, closeTo(corner, 2));
      }
    });

    test('a line of two points stays as it is', () {
      expect(thin([_at(0, 0), _at(0.1, 0)]), [_at(0, 0), _at(0.1, 0)]);
    });
  });

  group('lakePathLine', () {
    final frame = LocalFrame(9.05, 47.05);

    LakeOverlayPath hour({bool active = false}) => LakeOverlayPath(
      id: 'dive-1',
      active: active,
      points: [
        for (var i = 0; i < 3600; i++)
          LakeOverlayPoint(
            longitude: 9.05 + i * 5e-6,
            latitude: 47.05 + 2e-4 * math.sin(i / 40),
            depthMeters: 20 + 10 * math.sin(i / 90) + 0.4 * (i % 7),
          ),
      ],
    );

    test('an hour logged every second is drawn with a bounded number of '
        'points, the played back path with more', () {
      final other = lakePathLine(hour(), frame: frame, exaggeration: 3);
      expect(other.length, lakeLineMaxPoints);
      final active = lakePathLine(
        hour(active: true),
        frame: frame,
        exaggeration: 3,
      );
      expect(active.length, greaterThan(lakeLineMaxPoints));
      expect(active.length, lessThanOrEqualTo(lakeActiveLineMaxPoints));
    });

    test('depths are stretched for the line, not for its colour', () {
      final line = lakePathLine(
        const LakeOverlayPath(
          id: 'dive-1',
          points: [
            LakeOverlayPoint(longitude: 9.05, latitude: 47.05),
            // The same spot again would be a segment without a length.
            LakeOverlayPoint(longitude: 9.05, latitude: 47.05),
            LakeOverlayPoint(
              longitude: 9.05,
              latitude: 47.051,
              depthMeters: 12,
            ),
          ],
        ),
        frame: frame,
        exaggeration: 2,
      );
      expect(line, hasLength(2));
      expect(line.last.y, -24);
      expect(line.last.depth, 12);
    });

    test('a path that never moves has no line', () {
      const spot = LakeOverlayPoint(longitude: 9.05, latitude: 47.05);
      expect(
        lakePathLine(
          const LakeOverlayPath(id: 'dive-1', points: [spot, spot]),
          frame: frame,
          exaggeration: 1,
        ),
        isEmpty,
      );
    });
  });
}
