import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_day/domain/manual_pressure_matcher.dart';
import 'package:submersion/features/dive_day/domain/manual_pressure_observation.dart';

void main() {
  final base = DateTime.utc(2026, 12, 31, 7);
  ManualPressureObservation observation(
    String id,
    int minutes,
    double bar, {
    String? boundary,
    String context = '',
    String? tank,
    bool confirmed = false,
  }) {
    final at = base.add(Duration(minutes: minutes));
    return ManualPressureObservation(
      id: id,
      context: context,
      tankId: tank,
      pressureBar: bar,
      observedAt: at,
      boundary: boundary,
      assignmentConfirmed: confirmed,
      createdAt: at,
      updatedAt: at,
    );
  }

  test('proposes a late pre-entry reading without a narrow time window', () {
    final result = candidatesForBoundary(
      observations: [observation('start', -120, 200)],
      entry: base,
      exit: base.add(const Duration(hours: 1)),
      endpoint: 'start',
    );

    expect(result.map((o) => o.id), ['start']);
    expect(result.single.observedAt, base.subtract(const Duration(hours: 2)));
  });

  test('does not choose an independently tied endpoint candidate', () {
    final result = candidatesForBoundary(
      observations: [
        observation('end-a', 30, 70, boundary: 'end'),
        observation('end-b', 30, 210, boundary: 'start'),
      ],
      entry: base.subtract(const Duration(hours: 1)),
      exit: base.add(const Duration(hours: 1)),
      endpoint: 'end',
    );

    expect(result, isEmpty);
  });

  test('confirmed allocation is never proposed again', () {
    final result = candidatesForBoundary(
      observations: [observation('used', -1, 200, confirmed: true)],
      entry: base,
      exit: base.add(const Duration(hours: 1)),
      endpoint: 'start',
    );

    expect(result, isEmpty);
  });

  test(
    'adjacent dives use the first post-exit and last pre-entry facts even across a fill',
    () {
      final exit = base.add(const Duration(hours: 1));
      final next = base.add(const Duration(hours: 2));
      final rows = [
        observation('refill', 91, 210),
        observation('spent', 90, 55),
        observation('first', -120, 200),
      ];
      expect(
        candidatesForBoundary(
          observations: rows,
          entry: base,
          exit: exit,
          nextEntry: next,
          endpoint: 'end',
        ).single.id,
        'spent',
      );
      expect(
        candidatesForBoundary(
          observations: rows,
          entry: next,
          exit: next.add(const Duration(hours: 1)),
          previousExit: exit,
          endpoint: 'start',
        ).single.id,
        'refill',
      );
      expect(
        candidatesForBoundary(
          observations: [rows.first],
          entry: next,
          exit: next.add(const Duration(hours: 1)),
          previousExit: exit,
          endpoint: 'start',
        ),
        isEmpty,
      );
      expect(
        candidatesForBoundary(
          observations: [rows.first, observation('other', 91, 210)],
          entry: next,
          exit: next.add(const Duration(hours: 1)),
          endpoint: 'start',
        ),
        isEmpty,
      );
    },
  );

  test(
    'a new fill or swap belongs to the next start, never the previous exit',
    () {
      for (final event in ['fill', 'swap']) {
        final changed = observation('fresh', 15, 210, context: event);
        final observations = [
          changed,
          observation('other', 20, 190, tank: 'other'),
        ];
        expect(
          candidatesForBoundary(
            observations: observations,
            entry: base.subtract(const Duration(hours: 1)),
            exit: base,
            endpoint: 'end',
            tankId: 'mine',
          ),
          isEmpty,
        );
        expect(
          candidatesForBoundary(
            observations: observations,
            entry: base.add(const Duration(minutes: 30)),
            exit: base.add(const Duration(hours: 1)),
            endpoint: 'start',
            tankId: 'mine',
          ),
          [changed],
        );
      }
    },
  );
}
