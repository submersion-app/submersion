import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/profile_water_temperature.dart';

DiveProfilePoint _p(int t, double? temp) =>
    DiveProfilePoint(timestamp: t, depth: 10, temperature: temp);

void main() {
  group('ProfileWaterTemperature.minimumOf (issue #5273)', () {
    test('null for an empty profile', () {
      expect(ProfileWaterTemperature.minimumOf(const []), isNull);
    });

    test('null when no sample carries a temperature', () {
      expect(
        ProfileWaterTemperature.minimumOf([_p(0, null), _p(10, null)]),
        isNull,
      );
    });

    test('a single reading is the minimum', () {
      expect(
        ProfileWaterTemperature.minimumOf([
          _p(0, null),
          _p(10, 18.5),
          _p(20, null),
        ]),
        18.5,
      );
    });

    test('the minimum is the coldest reading, in any order', () {
      expect(
        ProfileWaterTemperature.minimumOf([_p(60, 19), _p(0, 24), _p(120, 14)]),
        14,
      );
    });

    test('sentinel and implausible readings are left out', () {
      // A computer with no thermistor reports a sentinel such as -128; a
      // decoder can yield NaN. Neither is water (the -2 to 40 C band the
      // dive repository applies too).
      expect(
        ProfileWaterTemperature.minimumOf([
          _p(0, -128),
          _p(60, 18),
          _p(120, double.nan),
          _p(180, 22),
          _p(240, 85),
        ]),
        18,
      );
    });

    test('null when every reading is implausible', () {
      expect(
        ProfileWaterTemperature.minimumOf([_p(0, -128), _p(60, 41)]),
        isNull,
      );
    });
  });

  group('ProfileWaterTemperature.underwaterRangeOf (issue #5273)', () {
    const of = ProfileWaterTemperature.underwaterRangeOf;

    test('null without a plausible reading, as hasInWaterReading says', () {
      for (final points in [
        <DiveProfilePoint>[],
        [_p(0, null), _p(10, null)],
        [_p(0, -128), _p(60, 41), _p(90, double.nan)],
      ]) {
        expect(of(points), isNull);
        expect(ProfileWaterTemperature.hasInWaterReading(points), isFalse);
      }
    });

    test('a single reading is its own maximum, minimum and average', () {
      final points = [_p(0, null), _p(10, 18.5), _p(20, null)];
      expect(of(points), (maximum: 18.5, minimum: 18.5, average: 18.5));
      expect(ProfileWaterTemperature.hasInWaterReading(points), isTrue);
    });

    test('the average is weighted by time, not by sample count', () {
      // 20 degrees for just over 10 minutes, then a sharp drop to 10 held for
      // one minute: a plain mean of the four rows reads 15. The first five
      // minutes are the sensor settling.
      final stats = of([_p(0, 20), _p(600, 20), _p(610, 10), _p(670, 10)])!;
      expect(stats.average, closeTo((310 * 20 + 60 * 10) / 370, 1e-9));
      expect(stats.maximum, 20);
      expect(stats.minimum, 10);
    });

    test('a sample without a temperature holds the reading before it', () {
      expect(of([_p(0, 20), _p(30, null), _p(60, null), _p(90, 10)]), (
        maximum: 20.0,
        minimum: 10.0,
        average: 20.0,
      ));
    });

    test('a change stored only at the end of a dive hardly moves it', () {
      // A profile that stores a temperature only when it changes: 20 degrees
      // for 40 minutes, then 10 for the last one. Bridged, it read 14.9.
      final stats = of([
        _p(0, 20),
        for (var t = 10; t < 2400; t += 10) _p(t, null),
        _p(2400, 10),
        _p(2460, null),
      ])!;
      expect(stats.average, closeTo((2100 * 20 + 60 * 10) / 2160, 1e-9));
    });

    test('underwater time before the first reading counts at it', () {
      final stats = of([_p(0, null), _p(60, 20), _p(120, 10), _p(180, null)])!;
      expect(stats.average, closeTo((120 * 20 + 60 * 10) / 180, 1e-9));
    });

    test('readings out of timestamp order are weighed in time order', () {
      expect(of([_p(60, 20), _p(0, 10), _p(120, 20)])!.average, 15);
    });

    test('implausible readings are left out', () {
      expect(
        of([
          _p(0, -128),
          _p(60, 18),
          _p(120, double.nan),
          _p(180, 22),
          _p(240, 85),
        ]),
        (maximum: 22.0, minimum: 18.0, average: 19.0),
      );
    });

    DiveProfilePoint at(int t, double depth, double temp) =>
        DiveProfilePoint(timestamp: t, depth: depth, temperature: temp);

    test('readings at the surface are the air, not the water', () {
      // A computer warmed by the sun before the dive and after it.
      expect(
        of([
          at(0, 0, 34),
          at(60, 5, 18),
          at(660, 5, 18),
          at(720, 0.5, 30),
          at(1320, 0, 32),
        ]),
        (maximum: 18.0, minimum: 18.0, average: 18.0),
      );
      // Nor does cold air set the minimum.
      expect(of([at(0, 0, -1), at(60, 5, 8), at(120, 5, 8)])!.minimum, 8);
      final deckOnly = [at(0, 0, 34), at(60, 1, 30)];
      expect(of(deckOnly), isNull);
      expect(ProfileWaterTemperature.hasInWaterReading(deckOnly), isFalse);
    });

    test('the surface interval of a combined dive does not count', () {
      // Twenty minutes at 10, an hour at the surface, ten minutes at 20. The
      // first five minutes are the sensor settling.
      expect(
        of([
          at(0, 10, 10),
          at(1200, 10, 10),
          at(1201, 0, 25),
          at(4799, 0, 25),
          at(4800, 10, 20),
          at(5400, 10, 20),
        ])!.average,
        closeTo((900 * 10 + 600 * 20) / 1500, 1e-9),
      );
    });

    test('a gap in the recording does not count as time underwater', () {
      // The second computer of a combined dive: the Combine writes the
      // surface samples into the primary computer's series only, and this one
      // stops and starts deeper than 1 m.
      final stats = of([
        for (var t = 0; t <= 1200; t += 10) at(t, 1.5, 10),
        for (var t = 4800; t <= 5400; t += 10) at(t, 1.5, 20),
      ])!;
      expect(stats.average, closeTo((900 * 10 + 600 * 20) / 1500, 1e-9));
    });

    test('samples at the same second count the same in either order', () {
      // Two readings at one second: their mean stands for the time, and each
      // still counts towards the maximum and the minimum.
      const before = DiveProfilePoint(timestamp: 0, depth: 5, temperature: 20);
      const cold = DiveProfilePoint(timestamp: 60, depth: 5, temperature: 10);
      const warm = DiveProfilePoint(timestamp: 60, depth: 5, temperature: 36);
      const after = DiveProfilePoint(timestamp: 120, depth: 5);
      for (final points in [
        [before, cold, warm, after],
        [before, warm, cold, after],
      ]) {
        expect(of(points), (maximum: 36.0, minimum: 10.0, average: 21.5));
      }
    });

    test('a surface sample at the second of an underwater one ends the '
        'descent in either order', () {
      for (final shared in [
        [at(30, 5, 20), at(30, 0, 30)],
        [at(30, 0, 30), at(30, 5, 20)],
      ]) {
        // Half a minute at 20 before it and a minute at 10 at the end; the
        // time between the two began at the surface.
        final stats = of([
          at(0, 5, 20),
          ...shared,
          at(120, 5, 10),
          at(180, 5, 10),
        ])!;
        expect(stats.average, closeTo((30 * 20 + 60 * 10) / 90, 1e-9));
        expect(stats.maximum, 20);
      }
    });

    test('a sparse recording is not taken for gaps', () {
      final stats = of([for (var t = 0; t <= 1800; t += 120) at(t, 10, 12)])!;
      expect(stats.average, 12);
    });

    test('a reading is not paired with one from before surfacing', () {
      // The computer wrote no temperature in the last 600 s before the
      // surface, nor in the first 300 s after it.
      expect(
        of([
          at(0, 10, 10),
          _p(600, null),
          at(660, 0, 25),
          at(4200, 0, 25),
          _p(4260, null),
          at(4560, 10, 20),
          at(4860, 10, 20),
        ])!.average,
        closeTo((300 * 10 + 600 * 20) / 900, 1e-9),
      );
    });

    test('a sensor still settling sets neither end', () {
      // Warm from the deck, in 26 degree water; then cold from winter air.
      for (final (deck, water) in [(34.0, 26.0), (-1.0, 5.0)]) {
        final stats = of([
          at(0, 0, deck),
          at(10, 3, deck),
          at(120, 10, (deck + water) / 2),
          for (var t = 300; t <= 1800; t += 60) at(t, 15, water),
        ])!;
        expect(stats, (maximum: water, minimum: water, average: water));
      }
    });

    test('a warm layer counts from the ascent through it', () {
      final stats = of([
        at(0, 3, 24),
        for (var t = 240; t <= 1800; t += 60) at(t, 25, 12),
        at(1860, 5, 24),
        at(2040, 5, 24),
      ])!;
      expect(stats.maximum, 24);
      expect(stats.minimum, 12);
    });

    test('a dive too short to settle keeps every reading', () {
      expect(of([at(0, 5, 24), at(200, 10, 18), at(500, 5, 18)])!.maximum, 24);
    });

    test('a descent without any reading does not count', () {
      expect(
        of([_p(0, null), _p(600, null), at(660, 0, 25), at(720, 10, 12)]),
        (maximum: 12.0, minimum: 12.0, average: 12.0),
      );
    });

    test('readings at one instant take their plain mean', () {
      expect(of([_p(5, 18), _p(5, 22)]), (
        maximum: 22.0,
        minimum: 18.0,
        average: 20.0,
      ));
    });
  });

  group('ProfileWaterTemperature.inWaterOf (issue #5579)', () {
    DiveProfilePoint d(int minute, double depth, double? temp) =>
        DiveProfilePoint(
          timestamp: minute * 60,
          depth: depth,
          temperature: temp,
        );

    test('null for an empty profile', () {
      expect(ProfileWaterTemperature.inWaterOf(const []), isNull);
    });

    test('null when no sample carries a temperature', () {
      expect(
        ProfileWaterTemperature.inWaterOf([
          d(0, 10, null),
          d(10, 10, null),
          d(20, 0, null),
        ]),
        isNull,
      );
    });

    test('null when the diver never went under the surface', () {
      expect(
        ProfileWaterTemperature.inWaterOf([
          d(0, 0.2, 28),
          d(5, 0.5, 28),
          d(10, 0, 28),
        ]),
        isNull,
      );
    });

    test('a reading taken only at the surface is not the water', () {
      // The deck reading is the only one; the dive itself logged none.
      expect(
        ProfileWaterTemperature.inWaterOf([
          d(0, 0, 33),
          d(1, 12, null),
          d(30, 12, null),
          d(31, 0, null),
        ]),
        isNull,
      );
    });

    test('a surface reading does not carry into the descent', () {
      // 34 C on deck, then nothing until 20 C appears twenty minutes down.
      final profile = [
        d(0, 0, 34),
        d(1, 15, null),
        d(20, 15, 20),
        d(30, 15, null),
        d(31, 0, null),
      ];

      expect(ProfileWaterTemperature.inWaterOf(profile), 20);
    });

    test('a warm layer below cool surface water is the dive temperature', () {
      // The issue's lake dive: about 29 C at entry, 33 to 34.5 C on the way
      // down, half an hour at 35 to 36 C, then cooling on the ascent and
      // the stop. Ten-odd readings over an hour, held between them.
      final profile = [
        d(0, 0, 29),
        d(2, 15, null),
        d(5, 28, 33),
        d(9, 25, 34.5),
        d(13, 22, 35),
        d(20, 18, 36),
        d(30, 15, 35.5),
        d(41, 12, 34),
        d(47, 9, 32),
        d(53, 5, 31),
        d(61, 3, 31),
        d(62, 0, 31),
      ];

      expect(ProfileWaterTemperature.minimumOf(profile), 29);
      expect(ProfileWaterTemperature.inWaterOf(profile), 35);
    });

    test('readings out of order are read in time order', () {
      final profile = [d(30, 15, 20), d(0, 0, 26), d(40, 0, 20), d(10, 15, 20)];

      expect(ProfileWaterTemperature.inWaterOf(profile), 20);
    });

    test('heat carried in from the deck does not win', () {
      // A wrist warmed on a sunny deck reads high for the first minutes
      // while the sensor catches up with 21 C water.
      final profile = [
        d(0, 0, 34),
        d(1, 8, 31),
        d(3, 14, 26),
        d(5, 18, 21),
        d(45, 5, 21),
        d(50, 0, 22),
      ];

      expect(ProfileWaterTemperature.inWaterOf(profile), 21);
    });

    test('time at the surface does not count', () {
      // A long surface swim in warm water before a short, cold descent.
      final profile = [
        d(0, 0.3, 28),
        d(30, 0.5, 28),
        d(31, 12, 18),
        d(50, 12, 18),
        d(51, 0, 28),
      ];

      expect(ProfileWaterTemperature.inWaterOf(profile), 18);
    });

    test('a dive shorter than the settle window still has a temperature', () {
      // Three minutes underwater: two at 26 C, one at 25 C.
      final profile = [d(0, 0, 27), d(1, 6, 26), d(3, 6, 25), d(4, 0, 26)];

      expect(ProfileWaterTemperature.inWaterOf(profile), 26);
    });

    test('a few seconds after the settle window do not stand for the dive', () {
      // Six minutes at 18 C, then the last 30 s of the ascent in a 24 C
      // surface layer, just past the window. Too little to read alone.
      final profile = [
        const DiveProfilePoint(timestamp: 0, depth: 0, temperature: 24),
        const DiveProfilePoint(timestamp: 30, depth: 8, temperature: 18),
        const DiveProfilePoint(timestamp: 300, depth: 6, temperature: 24),
        const DiveProfilePoint(timestamp: 360, depth: 0),
      ];

      expect(ProfileWaterTemperature.inWaterOf(profile), 18);
    });

    test('a surface interval does not use up the settle window', () {
      // One minute down, eight at the surface, then a second descent whose
      // first minutes still carry 30 C from the sun before settling at 20 C.
      final profile = [
        d(0, 0, 30),
        d(1, 5, 20),
        d(2, 0, 30),
        d(10, 0, 30),
        d(11, 10, 30),
        d(15, 10, 20),
        d(17, 10, 20),
        d(18, 0, 20),
      ];

      expect(ProfileWaterTemperature.inWaterOf(profile), 20);
    });

    test('sentinel and implausible readings are left out', () {
      final profile = [
        d(0, 0, -128),
        d(6, 20, 24),
        d(20, 20, double.nan),
        d(30, 20, 85),
        d(40, 0, 24),
      ];

      expect(ProfileWaterTemperature.inWaterOf(profile), 24);
    });
  });
}
