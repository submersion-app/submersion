import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/safety/domain/services/no_fly_instants.dart';
import 'package:submersion/features/safety/domain/services/no_fly_service.dart';

void main() {
  final now = DateTime.utc(2026, 12, 23, 22);

  test('reads the end in the zone of the dive position', () {
    // 14:20 in Cancun (UTC-5) is 19:20 UTC, whatever zone the phone is in.
    final dive = NoFlyDiveInput(
      endTime: DateTime.utc(2026, 12, 23, 14, 20),
      hadDecoObligation: true,
      latitude: 21.16,
      longitude: -86.85,
    );

    expect(noFlyEndInstant(dive, now: now), DateTime.utc(2026, 12, 23, 19, 20));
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

    expect(noFlyEndInstant(dive, now: now), DateTime.utc(2026, 12, 23, 20));
  });

  test('reads the entry of an open draft in the zone of its position', () {
    final dive = NoFlyDiveInput(
      endTime: DateTime.utc(2026, 12, 23, 17),
      hadDecoObligation: true,
      latitude: 21.16,
      longitude: -86.85,
      inWaterSince: DateTime.utc(2026, 12, 23, 16),
    );

    expect(noFlyInWaterInstant(dive), DateTime.utc(2026, 12, 23, 21));
  });

  test('a surfaced dive has no in-water time', () {
    final dive = NoFlyDiveInput(
      endTime: DateTime.utc(2026, 12, 23, 14, 20),
      hadDecoObligation: false,
    );

    expect(noFlyInWaterInstant(dive), isNull);
  });
}
