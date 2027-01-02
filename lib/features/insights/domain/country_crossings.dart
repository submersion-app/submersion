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
  final byYear = <int, List<_CountryRun>>{};
  for (final row in rows) {
    final country = _crossedCountry(row);
    if (country == null) continue;
    final runs = byYear.putIfAbsent(row.year, () => []);
    if (runs.isEmpty || !runs.last.includes(country)) {
      runs.add(_CountryRun.of(country));
    } else {
      runs.last = runs.last.joinedBy(country);
    }
  }
  // By year rather than by first dive: a dive can start in one year and be
  // dated in another.
  final years = byYear.keys.toList()..sort();
  return [
    for (final year in years)
      CountryCrossingYear(
        year: year,
        countries: List.unmodifiable([
          for (final run in byYear[year]!) run.country,
        ]),
      ),
  ];
}

/// Dives in a row in one country: the [country] to show for them, and every
/// name their sites give it.
///
/// All the names are kept because a code can tie together names that differ:
/// after "South Korea" and "Korea", both coded KR, a site that says only
/// "Korea" is still no border.
class _CountryRun {
  const _CountryRun(this.country, this._names);

  _CountryRun.of(CrossedCountry country) : this(country, {?country.name});

  final CrossedCountry country;
  final Set<String> _names;

  /// Whether a dive in [next] continues this run, however its site spells
  /// the country.
  ///
  /// Two codes decide. When one is missing, such as for a country typed as
  /// "Korea" beside one a geocoder coded, the names are compared as the
  /// country lookup folds them, so an accent, a hyphen or casing is no border.
  bool includes(CrossedCountry next) {
    if (country.code != null && next.code != null) {
      return country.code == next.code;
    }
    final name = next.name;
    if (name == null) return false;
    if (_names.contains(name)) return true;
    final key = countryLookupKey(name);
    return _names.any((known) => countryLookupKey(known) == key);
  }

  /// This run with a dive in [next], which takes over when it brings the
  /// code that gives the country a flag.
  _CountryRun joinedBy(CrossedCountry next) {
    final gainsCode = country.code == null && next.code != null;
    final name = next.name;
    final isNewName = name != null && !_names.contains(name);
    if (!gainsCode && !isNewName) return this;
    return _CountryRun(
      gainsCode ? next : country,
      isNewName ? {..._names, name} : _names,
    );
  }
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

/// What stands for "no country" in the app's languages ("not available",
/// "unknown", "none" and their short forms) and in exported data ("null"),
/// folded as the country lookup folds them, which drops periods.
final Set<String> _placeholders = {
  for (final text in const [
    // Short forms shared by several languages, and exported empty values.
    'NA', 'N/A', 'N-A', 'ND', 'N/D', 'N-D', 'null', 'NaN', //
    // English.
    'none', 'unknown', 'not available', 'not specified', 'unspecified',
    // German.
    'unbekannt', 'k.A.', 'k. A.', 'keine Angabe', 'nicht verfügbar', 'keine',
    // French.
    'inconnu', 'non disponible', 'non renseigné', 'aucun',
    // Spanish.
    'desconocido', 'no disponible', 'ninguno',
    // Italian.
    'sconosciuto', 'non disponibile', 'nessuno',
    // Dutch.
    'onbekend', 'niet beschikbaar', 'n.v.t.', 'geen',
    // Portuguese.
    'desconhecido', 'não disponível', 'nenhum',
    // Hungarian.
    'ismeretlen', 'nem elérhető', 'nincs adat', 'nincs',
    // Arabic.
    'غير معروف', 'غير متوفر',
    // Hebrew.
    'לא ידוע', 'לא זמין',
    // Japanese.
    '不明', 'なし',
    // Chinese.
    '未知', '无',
  ])
    countryLookupKey(text),
};

final RegExp _letter = RegExp(r'\p{L}', unicode: true);

String? _textOrNull(String? value) {
  final text = value?.trim() ?? '';
  return text.isEmpty ? null : text;
}
