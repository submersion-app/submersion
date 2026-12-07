import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/profile_temperature_stats.dart';

DiveProfilePoint _p(int t, double? temp) =>
    DiveProfilePoint(timestamp: t, depth: 10, temperature: temp);

void main() {
  group('ProfileTemperatureStats.minimumOf (issue #5273)', () {
    test('null for an empty profile', () {
      expect(ProfileTemperatureStats.minimumOf(const []), isNull);
    });

    test('null when no sample carries a temperature', () {
      expect(
        ProfileTemperatureStats.minimumOf([_p(0, null), _p(10, null)]),
        isNull,
      );
    });

    test('a single reading is the minimum', () {
      expect(
        ProfileTemperatureStats.minimumOf([
          _p(0, null),
          _p(10, 18.5),
          _p(20, null),
        ]),
        18.5,
      );
    });

    test('the minimum is the coldest reading, in any order', () {
      expect(
        ProfileTemperatureStats.minimumOf([_p(60, 19), _p(0, 24), _p(120, 14)]),
        14,
      );
    });

    test('sentinel and implausible readings are left out', () {
      // A computer with no thermistor reports a sentinel such as -128; a
      // decoder can yield NaN. Neither is water (the -2 to 40 C band the
      // dive repository applies too).
      expect(
        ProfileTemperatureStats.minimumOf([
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
        ProfileTemperatureStats.minimumOf([_p(0, -128), _p(60, 41)]),
        isNull,
      );
    });
  });
}
