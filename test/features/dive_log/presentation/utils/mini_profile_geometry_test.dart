import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/utils/mini_profile_geometry.dart';

const _profile = [
  DiveProfilePoint(timestamp: 60, depth: 0),
  DiveProfilePoint(timestamp: 120, depth: 10),
  DiveProfilePoint(timestamp: 240, depth: 20),
  DiveProfilePoint(timestamp: 360, depth: 0),
];

void main() {
  group('MiniProfileGeometry', () {
    test('secondsAtX maps the box width onto the time domain', () {
      final geometry = MiniProfileGeometry.of(_profile);

      expect(geometry.secondsAtX(0, 100), 0);
      expect(geometry.secondsAtX(100, 100), 360);
      expect(geometry.secondsAtX(50, 100), 180);
      expect(geometry.secondsAtX(-5, 100), 0);
      expect(geometry.secondsAtX(130, 100), 360);
    });

    test('dotOffset interpolates the drawn segment', () {
      final dot = MiniProfileGeometry.of(
        _profile,
      ).dotOffset(180, const Size(360, 44));

      expect(dot.dx, closeTo(180, 1e-9));
      // Depth 15 m of a 22 m axis (20 m deepest, plus the chart's 10%).
      expect(dot.dy, closeTo(15 / 22 * 44, 1e-9));
    });

    test('dotOffset follows the surface lead-in', () {
      final dot = MiniProfileGeometry.of(
        _profile,
      ).dotOffset(30, const Size(360, 44));

      expect(dot.dx, closeTo(30, 1e-9));
      expect(dot.dy, closeTo(0, 1e-9));
    });

    test('dotOffset clamps outside the domain', () {
      final geometry = MiniProfileGeometry.of(_profile);
      const size = Size(360, 44);

      expect(geometry.dotOffset(-40, size).dx, closeTo(0, 1e-9));
      final late = geometry.dotOffset(900, size);
      expect(late.dx, closeTo(360, 1e-9));
      expect(late.dy, closeTo(0, 1e-9));
    });

    test('an all-surface profile draws the dot on the top edge', () {
      final dot = MiniProfileGeometry.of(const [
        DiveProfilePoint(timestamp: 0, depth: 0),
        DiveProfilePoint(timestamp: 60, depth: 0),
      ]).dotOffset(30, const Size(100, 40));

      expect(dot.dy, 0);
      expect(dot.dx.isFinite, isTrue);
    });

    test('negative timestamps widen the domain (#4296)', () {
      final geometry = MiniProfileGeometry.of(const [
        DiveProfilePoint(timestamp: -30, depth: 0),
        DiveProfilePoint(timestamp: 30, depth: 5),
        DiveProfilePoint(timestamp: 90, depth: 0),
      ]);

      expect(geometry.minX, -30);
    });
  });
}
