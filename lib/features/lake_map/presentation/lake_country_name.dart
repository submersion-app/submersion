import 'package:submersion/core/geography/country_code.dart';
import 'package:submersion/core/geography/country_display_names.generated.dart';
import 'package:submersion/features/dive_sites/domain/constants/iso_countries.dart';

/// The name the lake list shows for the country [code] (issue #6007): the
/// CLDR name in [languageCode], the app's UI language; else the English
/// name, which is also what English and any language the table lacks get;
/// else the code itself, so a country new to the app still has a heading.
///
/// The English name is the one the site country field suggests, and CLDR's
/// for the territories that field leaves out (Greenland, the Faroe Islands).
String lakeCountryName(String code, String languageCode) =>
    cldrCountryDisplayNames[languageCode]?[code] ??
    _suggestedEnglishNames[code] ??
    cldrEnglishCountryNames[code] ??
    code;

/// [isoCountryNames] by code, built on first use.
final Map<String, String> _suggestedEnglishNames = {
  for (final name in isoCountryNames) ?countryCodeFor(name): name,
};
