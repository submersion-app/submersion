import 'package:equatable/equatable.dart';

import 'package:submersion/core/geography/country_code.dart';

/// One dive's place on the country borders card: the year it was logged in
/// and its site's stored country text and ISO code, in dive order.
typedef CountryCrossingRow = ({int year, String? country, String? code});

/// A country a diver entered, as one flag on the country borders card.
class CrossedCountry extends Equatable {
  const CrossedCountry({required this.code, required this.name})
    : assert(code != null || name != null, 'a country needs a code or a name');

  /// ISO 3166-1 alpha-2 code; null when the site's country text names no
  /// country the app recognises.
  final String? code;

  /// The country as the site stores it; null when it stores only a code.
  final String? name;

  CrossedCountry copyWith({String? code, String? name}) =>
      CrossedCountry(code: code ?? this.code, name: name ?? this.name);

  /// Whether both stand for one country, however their sites spell it.
  ///
  /// Two codes decide. When a site has none, such as a country typed as
  /// "Korea" beside one a geocoder coded, the names are compared as the
  /// country lookup folds them, so an accent, a hyphen or casing is no border.
  bool isSameCountryAs(CrossedCountry other) {
    if (code != null && other.code != null) return code == other.code;
    final (mine, theirs) = (name, other.name);
    return mine != null &&
        theirs != null &&
        countryLookupKey(mine) == countryLookupKey(theirs);
  }

  @override
  List<Object?> get props => [code, name];
}

/// One year's countries in the order they were dived, never the same one
/// twice in a row (issue #4850).
class CountryCrossingYear extends Equatable {
  const CountryCrossingYear({required this.year, required this.countries});

  final int year;
  final List<CrossedCountry> countries;

  CountryCrossingYear copyWith({int? year, List<CrossedCountry>? countries}) =>
      CountryCrossingYear(
        year: year ?? this.year,
        countries: countries ?? this.countries,
      );

  @override
  List<Object?> get props => [year, countries];
}

/// The years of [rows], which must be in dive order, each with a country for
/// its first dive and one more for every dive in a different country than the
/// dive before it.
///
/// A dive with no country is skipped, so it neither adds a flag nor splits a
/// run of dives in one country. A year with no country at all has no entry.
List<CountryCrossingYear> countryCrossingsByYear(
  Iterable<CountryCrossingRow> rows,
) {
  final byYear = <int, List<CrossedCountry>>{};
  for (final row in rows) {
    final country = _crossedCountry(row);
    if (country == null) continue;
    final countries = byYear.putIfAbsent(row.year, () => []);
    if (countries.isEmpty || !countries.last.isSameCountryAs(country)) {
      countries.add(country);
    } else if (countries.last.code == null && country.code != null) {
      // The same country, now with the code that gives it a flag.
      countries.last = country;
    }
  }
  // By year rather than by first dive: a dive can start in one year and be
  // dated in another.
  final years = byYear.keys.toList()..sort();
  return [
    for (final year in years)
      CountryCrossingYear(
        year: year,
        countries: List.unmodifiable(byYear[year]!),
      ),
  ];
}

CrossedCountry? _crossedCountry(CountryCrossingRow row) {
  final text = _textOrNull(row.country);
  final code = siteFlagCode(
    country: text,
    code: _textOrNull(row.code)?.toUpperCase(),
  );
  // "N/A" in the country field says there is none, as an empty field does.
  return code == null && (text == null || _isPlaceholder(text))
      ? null
      : CrossedCountry(code: code, name: text);
}

/// Whether [text] fills the country field without naming anything, as
/// imports and spreadsheets do.
bool _isPlaceholder(String text) =>
    !_letter.hasMatch(text) || _placeholders.contains(countryLookupKey(text));

/// "Not available" and "unknown" in the app's languages, folded as the
/// country lookup folds them.
final Set<String> _placeholders = {
  for (final text in const [
    'NA',
    'N/A',
    'N-A',
    'none',
    'unknown',
    'unbekannt',
    'inconnu',
    'desconocido',
    'sconosciuto',
    'onbekend',
    'desconhecido',
    'ismeretlen',
    'غير معروف',
    'לא ידוע',
    '不明',
    '未知',
  ])
    countryLookupKey(text),
};

final RegExp _letter = RegExp(r'\p{L}', unicode: true);

String? _textOrNull(String? value) {
  final text = value?.trim() ?? '';
  return text.isEmpty ? null : text;
}
