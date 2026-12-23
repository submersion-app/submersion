import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/utils/bearing_degrees.dart';

void main() {
  test('a bearing is held from 0 up to 360', () {
    expect(normalizeBearingDegrees(275), 275);
    expect(normalizeBearingDegrees(0), 0);
    expect(normalizeBearingDegrees(360), 0);
    expect(normalizeBearingDegrees(725), 5);
    expect(normalizeBearingDegrees(-10), 350);
    expect(normalizeBearingDegrees(359.5), 359.5);
  });

  group('a bearing read from a file', () {
    test('is a number, as text or as a value', () {
      expect(bearingFromImport('275'), 275);
      expect(bearingFromImport('  90 '), 90);
      expect(bearingFromImport(90), 90);
      expect(bearingFromImport(12.5), 12.5);
    });

    test('wraps onto the compass', () {
      expect(bearingFromImport('360'), 0);
      expect(bearingFromImport(725.0), 5);
      expect(bearingFromImport('-10'), 350);
    });

    test('is none when it is not a finite number', () {
      expect(bearingFromImport(null), isNull);
      expect(bearingFromImport(''), isNull);
      expect(bearingFromImport('west'), isNull);
      expect(bearingFromImport(double.nan), isNull);
      expect(bearingFromImport(double.infinity), isNull);
      expect(bearingFromImport('NaN'), isNull);
      expect(bearingFromImport(true), isNull);
    });
  });
}
