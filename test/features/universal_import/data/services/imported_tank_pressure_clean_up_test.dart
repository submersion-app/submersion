import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/universal_import/data/services/imported_tank_pressure_clean_up.dart';

/// The cylinder-pressure clean-up a file import applies, shared with resync
/// so the two cannot drift apart (issue #5519).
void main() {
  /// A 10 m dive that surfaces at 100 bar, then a surface tail that bleeds
  /// down to 70 bar.
  Map<String, dynamic> dive({required double? start, required double? end}) => {
    'tanks': [
      {'startPressure': start, 'endPressure': end},
    ],
    'profile': [
      for (final (t, depth, bar) in [
        (0, 10.0, 200.0),
        (600, 10.0, 150.0),
        (1200, 10.0, 100.0),
        (1260, 0.0, 85.0),
        (1320, 0.0, 70.0),
      ])
        {
          'timestamp': t,
          'depth': depth,
          'allTankPressures': [
            {'tankIndex': 0, 'pressure': bar},
          ],
        },
    ],
  };

  double? endOf(Map<String, dynamic> d) =>
      ((d['tanks'] as List).single as Map)['endPressure'] as double?;
  double? startOf(Map<String, dynamic> d) =>
      ((d['tanks'] as List).single as Map)['startPressure'] as double?;

  test('with the trim on, the end pressure is the surfacing reading', () {
    final cleaned = importedDiveTankPressures(
      dive(start: 200, end: 70),
      trimAtSurfacing: true,
    );

    expect(endOf(cleaned), 100.0);
  });

  test('with the trim off, the file\'s end pressure stands', () {
    final cleaned = importedDiveTankPressures(
      dive(start: 200, end: 70),
      trimAtSurfacing: false,
    );

    expect(endOf(cleaned), 70.0);
  });

  test('a dropout start is replaced whatever the trim says', () {
    for (final trim in [true, false]) {
      final cleaned = importedDiveTankPressures(
        dive(start: 0, end: 70),
        trimAtSurfacing: trim,
      );

      expect(startOf(cleaned), 200.0, reason: 'trimAtSurfacing: $trim');
    }
  });

  group('pressures the source left out (issue #6188)', () {
    test('are read from the cylinder\'s own readings', () {
      final cleaned = importedDiveTankPressures(
        dive(start: null, end: null),
        trimAtSurfacing: true,
      );

      expect(startOf(cleaned), 200.0);
      expect(endOf(cleaned), 100.0);
    });

    test('with the trim off, the end is the last reading', () {
      final cleaned = importedDiveTankPressures(
        dive(start: null, end: null),
        trimAtSurfacing: false,
      );

      expect(endOf(cleaned), 70.0);
    });

    test('only the missing one is filled', () {
      final cleaned = importedDiveTankPressures(
        dive(start: 210, end: null),
        trimAtSurfacing: true,
      );

      expect(startOf(cleaned), 210.0);
      expect(endOf(cleaned), 100.0);
    });

    test('a cylinder with no readings keeps none', () {
      final source = {...dive(start: null, end: null), 'profile': const []};

      expect(
        importedDiveTankPressures(source, trimAtSurfacing: true),
        same(source),
      );
    });

    for (final (name, times) in [
      ('at depth', [1200]),
      ('after surfacing', [1260, 1320]),
    ]) {
      test('a no-reading value the series ends on $name is passed over', () {
        final source = dive(start: null, end: null);
        final cutShort = {
          ...source,
          'profile': [
            for (final point in source['profile'] as List<Map<String, dynamic>>)
              if (times.contains(point['timestamp']))
                {
                  ...point,
                  'allTankPressures': [
                    {'tankIndex': 0, 'pressure': 564.5},
                  ],
                }
              else if ((point['timestamp'] as int) < times.first)
                point,
          ],
        };

        for (final trim in [true, false]) {
          final cleaned = importedDiveTankPressures(
            cutShort,
            trimAtSurfacing: trim,
          );

          expect(startOf(cleaned), 200.0, reason: 'trimAtSurfacing: $trim');
          expect(
            endOf(cleaned),
            times.first == 1200 ? 150.0 : 100.0,
            reason: 'trimAtSurfacing: $trim',
          );
        }
      });
    }

    test('readings no cylinder holds fill nothing', () {
      for (final bar in [0.0, 564.5]) {
        final source = {
          'tanks': [
            {'startPressure': null, 'endPressure': null},
          ],
          'profile': [
            for (final t in [0, 60, 120])
              {
                'timestamp': t,
                'depth': 10.0,
                'allTankPressures': [
                  {'tankIndex': 0, 'pressure': bar},
                ],
              },
          ],
        };
        final cleaned = importedDiveTankPressures(
          source,
          trimAtSurfacing: true,
        );

        expect(startOf(cleaned), isNull, reason: '$bar bar');
        expect(endOf(cleaned), isNull, reason: '$bar bar');
      }
    });
  });
}
