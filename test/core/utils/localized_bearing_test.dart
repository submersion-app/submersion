import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/utils/localized_bearing.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final de = lookupAppLocalizations(const Locale('de'));

  test('three digits and the nearest compass point', () {
    expect(localizedBearing(en, 0), '000° N');
    expect(localizedBearing(en, 42), '042° NE');
    expect(localizedBearing(en, 90), '090° E');
    expect(localizedBearing(en, 135), '135° SE');
    expect(localizedBearing(en, 180), '180° S');
    expect(localizedBearing(en, 225), '225° SW');
    expect(localizedBearing(en, 270), '270° W');
    expect(localizedBearing(en, 315), '315° NW');
  });

  test('just short of a full turn is north, not 360', () {
    expect(localizedBearing(en, 359.7), '000° N');
    expect(localizedBearing(en, 359.4), '359° N');
  });

  test('in the words of the language', () {
    expect(localizedBearing(de, 42), '042° NO');
  });
}
