import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_centers/domain/services/stamp_mask.dart';
import 'package:submersion/features/dive_centers/domain/services/stamp_tracer.dart';

/// Builds a mask from rows of text: '#' is ink, anything else paper.
StampMask maskOf(List<String> rows) {
  final mask = StampMask.blank(rows.first.length, rows.length);
  for (var y = 0; y < rows.length; y++) {
    for (var x = 0; x < rows[y].length; x++) {
      if (rows[y][x] == '#') mask.set(x, y);
    }
  }
  return mask;
}

void main() {
  group('traceOutlines', () {
    test('one pixel is one ring of four corners', () {
      final rings = traceOutlines(maskOf(['#']));

      expect(rings, hasLength(1));
      expect(rings.single.toSet(), {(0, 0), (1, 0), (1, 1), (0, 1)});
    });

    test('a square with a hole is an outline and a hole', () {
      final rings = traceOutlines(maskOf(['###', '#.#', '###']));

      expect(rings, hasLength(2));
    });

    test('two blobs touching only at a corner close into rings', () {
      final rings = traceOutlines(maskOf(['#.', '.#']));

      expect(rings, hasLength(2));
      for (final ring in rings) {
        expect(ring, hasLength(4));
      }
    });

    test('an empty mask has no rings', () {
      expect(traceOutlines(maskOf(['...', '...'])), isEmpty);
    });
  });

  group('simplifyRing', () {
    test('keeps the corners of a rectangle and drops points on its sides', () {
      final ring = [
        for (var x = 0; x < 10; x++) (x, 0),
        for (var y = 0; y < 4; y++) (10, y),
        for (var x = 10; x > 0; x--) (x, 4),
        for (var y = 4; y > 0; y--) (0, y),
      ];

      expect(simplifyRing(ring, 0.5).toSet(), {
        (0, 0),
        (10, 0),
        (10, 4),
        (0, 4),
      });
    });

    test('a fine staircase becomes a diagonal', () {
      final ring = <(int, int)>[];
      for (var i = 0; i < 20; i++) {
        ring
          ..add((i, i))
          ..add((i + 1, i));
      }
      ring
        ..add((20, 20))
        ..add((0, 20));

      expect(simplifyRing(ring, 1.0).length, lessThanOrEqualTo(4));
    });

    test('never returns fewer than three points', () {
      final ring = [(0, 0), (1, 0), (1, 1), (0, 1)];

      expect(simplifyRing(ring, 10).length, greaterThanOrEqualTo(3));
    });
  });

  group('cutCorners', () {
    test('a pixel staircase becomes a straight diagonal', () {
      // Corners of a ring whose lower left side is a staircase of 1 px steps.
      final ring = <(int, int)>[(0, 0), (10, 0), (10, 10)];
      for (var i = 10; i > 0; i--) {
        ring
          ..add((i - 1, i))
          ..add((i - 1, i - 1));
      }
      ring.removeLast();

      final smooth = simplifySmoothRing(cutCorners(ring), 0.6);

      // Two straight sides and one diagonal, give or take the cut ends.
      expect(smooth.length, lessThanOrEqualTo(6));
    });

    test('a long straight side keeps its corner within half a pixel', () {
      final cut = cutCorners([(0, 0), (40, 0), (40, 20), (0, 20)]);

      expect(cut, contains((39.5, 0.0)));
      expect(cut, contains((40.0, 0.5)));
      for (final (x, y) in cut) {
        expect(x, inInclusiveRange(0, 40));
        expect(y, inInclusiveRange(0, 20));
      }
    });

    test('a bump of several pixels on an edge survives', () {
      final ring = [
        (0, 0),
        (20, 0),
        (20, 4),
        (24, 4),
        (24, 8),
        (20, 8),
        (20, 30),
        (0, 30),
      ];

      final smooth = simplifySmoothRing(cutCorners(ring), 0.6);

      expect(
        smooth.any((p) => p.$1 > 22),
        isTrue,
        reason: 'the 4 px bump is real ink, not a pixel step',
      );
    });
  });

  group('ringsToPathData', () {
    test(
      'writes each ring as a closed move-line path, shifted by an offset',
      () {
        final d = ringsToPathData(
          [
            [(2.0, 3.0), (4.5, 3.0), (4.5, 5.5)],
          ],
          offsetX: 2,
          offsetY: 3,
        );

        expect(d, 'M0 0L2.5 0L2.5 2.5Z');
      },
    );
  });
}
