import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/geography/country_code.dart';
import 'package:submersion/core/geography/country_display_names.generated.dart';
import 'package:submersion/features/dive_sites/domain/constants/iso_countries.dart';
import 'package:submersion/features/lake_map/presentation/lake_country_name.dart';

void main() {
  test('names a country in the app language', () {
    expect(lakeCountryName('CH', 'de'), 'Schweiz');
    expect(lakeCountryName('AT', 'fr'), 'Autriche');
  });

  test('English, and languages the table lacks, use the English name', () {
    expect(lakeCountryName('CH', 'en'), 'Switzerland');
    expect(lakeCountryName('FI', 'xx'), 'Finland');
  });

  test('English names the territories the site field does not suggest', () {
    expect(lakeCountryName('GL', 'en'), 'Greenland');
    expect(lakeCountryName('FO', 'en'), 'Faroe Islands');
    expect(lakeCountryName('AX', 'xx'), 'Åland Islands');
  });

  test('English names every code another language names', () {
    final unnamed = {
      for (final names in cldrCountryDisplayNames.values)
        for (final code in names.keys)
          if (lakeCountryName(code, 'en') == code) code,
    };
    expect(unnamed, isEmpty);
  });

  test('English keeps the spelling the site country field suggests', () {
    for (final name in isoCountryNames) {
      expect(lakeCountryName(countryCodeFor(name)!, 'en'), name);
    }
  });

  test('Kosovo has a name, though its code is only user-assigned', () {
    expect(lakeCountryName('XK', 'en'), 'Kosovo');
    for (final language in cldrCountryDisplayNames.keys) {
      expect(lakeCountryName('XK', language), isNot('XK'), reason: language);
    }
  });

  test('a code without a name shows as itself', () {
    expect(lakeCountryName('QQ', 'de'), 'QQ');
  });
}
