import 'package:submersion/core/geography/country_code.dart';
import 'package:submersion/core/geography/country_display_names.generated.dart';
import 'package:submersion/features/dive_sites/domain/constants/iso_countries.dart';

/// The name the lake list shows for the country [code] (issue #6007): the
/// CLDR name in [languageCode], the app's UI language; else the English
/// name, which is also what English and any language the table lacks get;
/// else the code itself, so a country new to the app still has a heading.
String lakeCountryName(String code, String languageCode) =>
    cldrCountryDisplayNames[languageCode]?[code] ?? _englishNames[code] ?? code;

/// [isoCountryNames] by code, built on first use.
final Map<String, String> _englishNames = {
  for (final name in isoCountryNames) ?countryCodeFor(name): name,
};
