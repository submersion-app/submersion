import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/utils/bearing_cardinal.dart';
import 'package:submersion/l10n/arb/app_localizations_de.dart';
import 'package:submersion/l10n/arb/app_localizations_en.dart';

void main() {
  test('the compass point wraps at north', () {
    expect(cardinalIndex(0), 0);
    expect(cardinalIndex(359.6), 0);
    expect(cardinalIndex(22.4), 0);
    expect(cardinalIndex(22.5), 1);
    expect(cardinalIndex(90), 2);
    expect(cardinalIndex(180), 4);
    expect(cardinalIndex(275), 6);
    expect(cardinalIndex(-90), 6);
    expect(cardinalIndex(337.5), 0);
    expect(cardinalIndex(337.4), 7);
  });

  test('every compass point has its name', () {
    final l = AppLocalizationsEn();
    expect(
      [
        for (var point = 0; point < 8; point++) point * 45.0,
      ].map((degrees) => formatMagneticBearing(degrees, l).split(' ').last),
      [
        l.enum_currentDirection_north,
        l.enum_currentDirection_northEast,
        l.enum_currentDirection_east,
        l.enum_currentDirection_southEast,
        l.enum_currentDirection_south,
        l.enum_currentDirection_southWest,
        l.enum_currentDirection_west,
        l.enum_currentDirection_northWest,
      ].map((name) => name.split(' ').last),
    );
  });

  test('a bearing reads as three digits and its compass point', () {
    final l = AppLocalizationsEn();
    expect(formatMagneticBearing(275, l), '275° West');
    expect(formatMagneticBearing(5, l), '005° North');
    expect(formatMagneticBearing(45, l), '045° North-East');
    expect(formatMagneticBearing(180, l), '180° South');
  });

  test('a bearing that rounds up to 360 reads as north, 000', () {
    expect(formatMagneticBearing(359.6, AppLocalizationsEn()), '000° North');
  });

  test('the digits alone wrap after rounding, as the full form does', () {
    expect(formatBearingDigits(5), '005°');
    expect(formatBearingDigits(275.4), '275°');
    expect(formatBearingDigits(359.6), '000°');
    expect(formatBearingDigits(725), '005°');
    expect(wholeBearingDegrees(-0.4), 0);
  });

  test('the compass point is in the reader language', () {
    final de = AppLocalizationsDe();
    expect(
      formatMagneticBearing(275, de),
      '275° ${de.enum_currentDirection_west}',
    );
  });
}
