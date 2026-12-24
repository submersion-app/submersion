import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/safety/domain/services/no_fly_instants.dart';
import 'package:submersion/features/safety/domain/services/no_fly_service.dart';

void main() {
  final now = DateTime.utc(2026, 12, 23, 22);

  /// The clock of a phone [hours] ahead of UTC, whatever zone the suite runs
  /// in.
  DateTime Function(DateTime) phoneAt(int hours) =>
      (wallClock) => wallClock.subtract(Duration(hours: hours));

  test('reads the end in the zone of the dive position', () {
    // 14:20 in Cancun (UTC-5) is 19:20 UTC.
    final dive = NoFlyDiveInput(
      endTime: DateTime.utc(2026, 12, 23, 14, 20),
      hadDecoObligation: true,
      latitude: 21.16,
      longitude: -86.85,
    );

    expect(
      noFlyEndInstant(dive, now: now, onPhone: phoneAt(-5)),
      DateTime.utc(2026, 12, 23, 19, 20),
    );
  });

  test('falls back to the phone zone without a position', () {
    final dive = NoFlyDiveInput(
      endTime: DateTime.utc(2026, 12, 23, 14, 20),
      hadDecoObligation: false,
    );

    expect(
      noFlyEndInstant(dive, now: now),
      fromWallClockUtc(dive.endTime).toUtc(),
    );
  });

  test('half a position is no position', () {
    final dive = NoFlyDiveInput(
      endTime: DateTime.utc(2026, 12, 23, 14, 20),
      hadDecoObligation: false,
      latitude: 21.16,
    );

    expect(
      noFlyEndInstant(dive, now: now),
      fromWallClockUtc(dive.endTime).toUtc(),
    );
  });

  test('a dive still in the water ends at now, wherever it is', () {
    final dive = NoFlyDiveInput(
      endTime: DateTime.utc(2026, 12, 23, 23),
      hadDecoObligation: true,
      latitude: 21.16,
      longitude: -86.85,
      inWaterSince: DateTime.utc(2026, 12, 23, 16),
    );

    expect(noFlyEndInstant(dive, now: now), now);
  });

  test('reads a dive on the far side of the date line', () {
    // Fiji (UTC+12): 08:00 on the 24th is 20:00 UTC on the 23rd.
    final dive = NoFlyDiveInput(
      endTime: DateTime.utc(2026, 12, 24, 8),
      hadDecoObligation: false,
      latitude: -17.8,
      longitude: 177.4,
    );

    expect(
      noFlyEndInstant(dive, now: now, onPhone: phoneAt(12)),
      DateTime.utc(2026, 12, 23, 20),
    );
  });

  test('reads the entry of an open draft in the zone of its position', () {
    final dive = NoFlyDiveInput(
      endTime: DateTime.utc(2026, 12, 23, 17),
      hadDecoObligation: true,
      latitude: 21.16,
      longitude: -86.85,
      inWaterSince: DateTime.utc(2026, 12, 23, 16),
    );

    expect(
      noFlyInWaterInstant(dive, now: now, onPhone: phoneAt(-5)),
      DateTime.utc(2026, 12, 23, 21),
    );
  });

  test('a surfaced dive has no in-water time', () {
    final dive = NoFlyDiveInput(
      endTime: DateTime.utc(2026, 12, 23, 14, 20),
      hadDecoObligation: false,
    );

    expect(noFlyInWaterInstant(dive, now: now), isNull);
  });

  group('where the site and the phone are on different clocks', () {
    // Off the Maldives (UTC+5).
    NoFlyDiveInput maldives({DateTime? end, DateTime? since}) => NoFlyDiveInput(
      endTime: end ?? DateTime.utc(2026, 12, 23, 11),
      hadDecoObligation: true,
      latitude: 4.17,
      longitude: 73.51,
      inWaterSince: since,
    );

    test('a dive timed by a phone still on home time keeps its end', () {
      // Surfaced tapped at 11:00 on a phone at UTC-5: 16:00 UTC, not the
      // 06:00 UTC the site's clock would make it.
      expect(
        noFlyEndInstant(maldives(), now: now, onPhone: phoneAt(-5)),
        DateTime.utc(2026, 12, 23, 16),
      );
    });

    test('a site taken for the country across the water loses no hour', () {
      // Jackson Reef, Egypt (UTC+2 in winter), resolves to Saudi time.
      final dive = NoFlyDiveInput(
        endTime: DateTime.utc(2026, 12, 23, 14, 20),
        hadDecoObligation: false,
        latitude: 28.0075,
        longitude: 34.4720,
      );

      expect(
        noFlyEndInstant(dive, now: now, onPhone: phoneAt(2)),
        DateTime.utc(2026, 12, 23, 12, 20),
      );
    });

    test('a flight east takes nothing off', () {
      expect(
        noFlyEndInstant(maldives(), now: now, onPhone: phoneAt(9)),
        DateTime.utc(2026, 12, 23, 6),
      );
    });

    test('a phone reading later than now cannot be the end', () {
      expect(
        noFlyEndInstant(
          maldives(end: DateTime.utc(2026, 12, 23, 18)),
          now: now,
          onPhone: phoneAt(-5),
        ),
        DateTime.utc(2026, 12, 23, 13),
      );
    });

    test('a phone reading of exactly now counts', () {
      expect(
        noFlyEndInstant(
          maldives(end: DateTime.utc(2026, 12, 23, 17)),
          now: now,
          onPhone: phoneAt(-5),
        ),
        now,
      );
    });

    test('an open draft began when the phone says it did', () {
      // Entered water tapped an hour ago: the site's clock would make it
      // eleven, and the widget would ask whether the diver surfaced.
      expect(
        noFlyInWaterInstant(
          maldives(since: DateTime.utc(2026, 12, 23, 16)),
          now: now,
          onPhone: phoneAt(-5),
        ),
        DateTime.utc(2026, 12, 23, 21),
      );
    });

    test('the end by the site alone does not follow the phone', () {
      expect(noFlySiteEndInstant(maldives()), DateTime.utc(2026, 12, 23, 6));
    });
  });
}
