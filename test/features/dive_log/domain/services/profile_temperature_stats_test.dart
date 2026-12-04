import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/profile_temperature_stats.dart';

DiveProfilePoint _p(int t, double? temp) =>
    DiveProfilePoint(timestamp: t, depth: 10, temperature: temp);

void main() {
  group('ProfileTemperatureStats.fromProfile (issue #5273)', () {
    test('null for an empty profile', () {
      expect(ProfileTemperatureStats.fromProfile(const []), isNull);
    });

    test('null when no sample carries a temperature', () {
      expect(
        ProfileTemperatureStats.fromProfile([_p(0, null), _p(10, null)]),
        isNull,
      );
    });

    test('a single reading is its own average and maximum', () {
      final stats = ProfileTemperatureStats.fromProfile([
        _p(0, null),
        _p(10, 18.5),
        _p(20, null),
      ])!;
      expect(stats.minimum, 18.5);
      expect(stats.average, 18.5);
      expect(stats.maximum, 18.5);
    });

    test('the minimum and maximum are the extreme readings', () {
      final stats = ProfileTemperatureStats.fromProfile([
        _p(0, 24),
        _p(60, 19),
        _p(120, 14),
      ])!;
      expect(stats.minimum, 14);
      expect(stats.maximum, 24);
    });

    test('the average is weighted by time, not by sample count', () {
      // 20 degrees for 10 minutes, then a sharp drop to 10 degrees held for
      // one minute: a plain mean of the four rows reads 15, but the water
      // was 20 degrees for most of the dive.
      final stats = ProfileTemperatureStats.fromProfile([
        _p(0, 20),
        _p(600, 20),
        _p(610, 10),
        _p(670, 10),
      ])!;
      // Trapezoids: 600 s at 20, 10 s at 15, 60 s at 10 over 670 s.
      expect(
        stats.average,
        closeTo((600 * 20 + 10 * 15 + 60 * 10) / 670, 1e-9),
      );
    });

    test('samples without a temperature are bridged, not read as zero', () {
      final stats = ProfileTemperatureStats.fromProfile([
        _p(0, 20),
        _p(30, null),
        _p(60, null),
        _p(90, 20),
      ])!;
      expect(stats.average, 20);
    });

    test('readings out of timestamp order are weighed in time order', () {
      // A source series can arrive unsorted. In time order this is 10, then
      // 20 for the second minute: (60 * 15 + 60 * 20) / 120 = 17.5. Read in
      // list order it would bridge 0 s to 120 s alone and give 15.
      final stats = ProfileTemperatureStats.fromProfile([
        _p(60, 20),
        _p(0, 10),
        _p(120, 20),
      ])!;
      expect(stats.average, 17.5);
    });

    test('sentinel and implausible readings are left out', () {
      // A computer with no thermistor reports a sentinel such as -128; a
      // decoder can yield NaN. Neither is water (the -2 to 40 C band the
      // dive repository applies too).
      final stats = ProfileTemperatureStats.fromProfile([
        _p(0, -128),
        _p(60, 18),
        _p(120, double.nan),
        _p(180, 22),
        _p(240, 85),
      ])!;
      expect(stats.minimum, 18);
      expect(stats.maximum, 22);
      expect(stats.average, 20);
    });

    test('null when every reading is implausible', () {
      expect(
        ProfileTemperatureStats.fromProfile([_p(0, -128), _p(60, 41)]),
        isNull,
      );
    });

    test('readings at one instant fall back to their plain mean', () {
      final stats = ProfileTemperatureStats.fromProfile([
        _p(5, 18),
        _p(5, 22),
      ])!;
      expect(stats.average, 20);
      expect(stats.maximum, 22);
    });
  });
}
