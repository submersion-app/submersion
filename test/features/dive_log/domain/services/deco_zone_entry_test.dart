import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_log/domain/services/deco_zone_entry.dart';

List<DecoZoneSample> _samples(List<(int, double, double)> points) => [
  for (final (seconds, depth, zone) in points)
    (seconds: seconds, depthMeters: depth, zoneMeters: zone),
];

void main() {
  test('interpolates the crossing between two samples', () {
    final entry = decoZoneEntryOf(
      _samples([
        (0, 0, -1),
        (200, 40, 5),
        (1800, 40, 29),
        (1860, 30, 29),
        (1880, 28, 29),
        (2000, 0, 12),
      ]),
    )!;
    expect(entry.depthMeters, closeTo(29, 1e-9));
    expect(entry.seconds, closeTo(1870, 1e-9));
  });

  test('a long oxygen stop that clears past the diver does not move it', () {
    final entry = decoZoneEntryOf(
      _samples([
        (0, 0, -1),
        (200, 60, 10),
        (1700, 60, 45.3),
        (1800, 45.4, 45.3),
        (1810, 45.2, 45.3),
        (2400, 6, 20),
        (4800, 6, 5.5),
        (5000, 5.5, 5.1),
        (5010, 5.0, 5.1),
        (5060, 0, 5.1),
      ]),
    )!;
    expect(entry.depthMeters, closeTo(45.3, 0.1));
  });

  test('a multilevel dive is marked on its last deep ascent', () {
    final entry = decoZoneEntryOf(
      _samples([
        (0, 0, -1),
        (200, 60, 10),
        (1000, 60, 42.6),
        (1100, 43, 42.6),
        (1120, 42, 42.6),
        (1300, 30, 35),
        (1900, 30, 29),
        (3300, 30, 22.7),
        (3400, 23, 22.7),
        (3410, 22, 22.7),
        (3700, 0, 8),
      ]),
    )!;
    expect(entry.depthMeters, closeTo(22.7, 0.1));
  });

  test('a yo-yo dive is marked on its last ascent', () {
    final entry = decoZoneEntryOf(
      _samples([
        (0, 0, -1),
        (200, 60, 45),
        (300, 46, 45),
        (320, 44, 45),
        (500, 55, 47),
        (600, 48, 47),
        (620, 46, 47),
        (900, 0, 20),
      ]),
    )!;
    expect(entry.depthMeters, closeTo(47, 1e-9));
  });

  test('the only crossing counts however shallow it is', () {
    final entry = decoZoneEntryOf(
      _samples([
        (0, 0, -1),
        (100, 20, 2),
        (1200, 20, 5),
        (1300, 6, 5),
        (1310, 4, 5),
        (1400, 0, 5),
      ]),
    )!;
    expect(entry.depthMeters, closeTo(5, 1e-9));
  });

  test('of several shallow crossings the deepest counts', () {
    final entry = decoZoneEntryOf(
      _samples([
        (0, 0, -1),
        (100, 30, 2),
        (1300, 9, 8),
        (1310, 7, 8),
        (1400, 6, 5),
        (1500, 4, 5),
        (1600, 0, 5),
      ]),
    )!;
    expect(entry.depthMeters, closeTo(8, 1e-9));
  });

  test('starting a repetitive dive inside the zone is not an entry', () {
    expect(
      decoZoneEntryOf(_samples([(0, 0, 3), (30, 4, 3), (300, 20, 6)])),
      isNull,
    );
  });

  test('no crossing is null', () {
    expect(decoZoneEntryOf(_samples([(0, 0, -1), (100, 10, 2)])), isNull);
    expect(decoZoneEntryOf(_samples([(0, 5, 1)])), isNull);
    expect(decoZoneEntryOf(const []), isNull);
  });

  group('with a known ascent start', () {
    // In at 29 m, cleared at an 18 m stop, in again at 16.5 m.
    final longStop = _samples([
      (0, 0, -1),
      (140, 40, 5),
      (2400, 40, 29.5),
      (2460, 31, 29.5),
      (2480, 28, 29.5),
      (2600, 18, 24),
      (3200, 18, 16.5),
      (3220, 17, 16.5),
      (3240, 16, 16.5),
      (3600, 0, 12),
    ]);

    test('a stop that clears the tissues does not move it', () {
      final entry = decoZoneEntryOf(longStop, ascentStartSeconds: 2400)!;
      expect(entry.depthMeters, closeTo(29.5, 0.5));
      // Without it the rule can only go by depth.
      expect(decoZoneEntryOf(longStop)!.depthMeters, closeTo(16.5, 0.5));
    });

    test('a crossing before it is not the final ascent', () {
      final multilevel = _samples([
        (0, 0, -1),
        (200, 60, 42),
        (300, 41, 42),
        (400, 30, 35),
        (1900, 30, 22.7),
        (2000, 22, 22.7),
        (2300, 0, 8),
      ]);
      expect(
        decoZoneEntryOf(multilevel, ascentStartSeconds: 1900)!.depthMeters,
        closeTo(22.7, 0.1),
      );
    });

    test('already in the zone, the entry lies before it', () {
      expect(
        decoZoneEntryOf(longStop, ascentStartSeconds: 2600)!.depthMeters,
        closeTo(29.5, 0.5),
      );
    });

    test('never shallower than the zone is null', () {
      expect(
        decoZoneEntryOf(
          _samples([(0, 0, -1), (100, 10, 2), (200, 10, 3)]),
          ascentStartSeconds: 100,
        ),
        isNull,
      );
    });
  });
}
