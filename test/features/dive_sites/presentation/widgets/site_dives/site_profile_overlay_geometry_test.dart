import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/site_dives/site_profile_overlay_geometry.dart';

List<DiveProfilePoint> _line(List<(int, double)> points) => [
  for (final (t, d) in points) DiveProfilePoint(timestamp: t, depth: d),
];

void main() {
  const size = Size(400, 200);

  test('an empty set is empty and maps without dividing by zero', () {
    final geometry = SiteProfileOverlayGeometry.of(const {});

    expect(geometry.isEmpty, isTrue);
    final offset = geometry.toOffset(
      const DiveProfilePoint(timestamp: 0, depth: 0),
      size,
    );
    expect(offset, Offset.zero);
  });

  test('a single surface sample maps to the origin', () {
    final geometry = SiteProfileOverlayGeometry.of({
      'a': _line([(0, 0)]),
    });

    expect(geometry.isEmpty, isFalse);
    expect(geometry.toOffset(geometry.lineOf('a').first, size), Offset.zero);
  });

  test('the axes span the longest and the deepest dive', () {
    final geometry = SiteProfileOverlayGeometry.of({
      'a': _line([(0, 0), (1500, 18), (3000, 0)]),
      'b': _line([(0, 0), (2000, 28), (4200, 0)]),
    });

    expect(geometry.maxSeconds, 4200);
    expect(geometry.maxDepth, 28);
    expect(
      geometry.toOffset(
        const DiveProfilePoint(timestamp: 2100, depth: 14),
        size,
      ),
      const Offset(200, 100),
    );
  });

  group('nearestDiveId', () {
    // Two flat lines across the chart at y = 100 and y = 120 (depth 10 and
    // 12 of 20 over a 200 px tall chart).
    final geometry = SiteProfileOverlayGeometry.of({
      'shallow': _line([(0, 10), (1000, 10)]),
      'deep': _line([(0, 12), (1000, 12), (1000, 20)]),
    });

    test('picks the nearer of two lines', () {
      expect(geometry.nearestDiveId(const Offset(200, 90), size), 'shallow');
      expect(geometry.nearestDiveId(const Offset(200, 128), size), 'deep');
    });

    test('returns null for a tap far from every line', () {
      expect(geometry.nearestDiveId(const Offset(200, 40), size), isNull);
    });
  });

  test('the axes also fit a line given to fit, beyond the drawn ones', () {
    final geometry = SiteProfileOverlayGeometry.of({
      'a': _line([(0, 0), (1500, 27.6), (3000, 0)]),
    }, fit: _line([(0, 0), (1490, 28.4), (3060, 0)]));

    expect(geometry.maxDepth, 28.4);
    expect(geometry.maxSeconds, 3060);
  });
}
