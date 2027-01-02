import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/insights/domain/country_crossings.dart';

/// Issue #4850: one flag per change of country, year by year.
void main() {
  CountryCrossingRow row(int year, String? country, [String? code]) =>
      (year: year, country: country, code: code);

  Map<int, List<String?>> names(List<CountryCrossingRow> rows) => {
    for (final year in countryCrossingsByYear(rows))
      year.year: [for (final country in year.countries) country.name],
  };

  test('no dives give no years', () {
    expect(countryCrossingsByYear(const []), isEmpty);
  });

  test('a country is added only when it differs from the last dive', () {
    expect(
      names([
        row(2025, 'Germany'),
        row(2025, 'Germany'),
        row(2025, 'Italy'),
        row(2025, 'Germany'),
      ]),
      {
        2025: ['Germany', 'Italy', 'Germany'],
      },
    );
  });

  test('each year starts again with its first country', () {
    expect(names([row(2024, 'Germany'), row(2025, 'Germany')]), {
      2024: ['Germany'],
      2025: ['Germany'],
    });
  });

  test('a dive without a country is skipped and splits nothing', () {
    expect(
      names([
        row(2024, null),
        row(2025, 'Germany'),
        row(2025, '  ', ''),
        row(2025, 'Germany'),
      ]),
      {
        2025: ['Germany'],
      },
    );
  });

  test('a name with and without a code is one country, and keeps its flag', () {
    final years = countryCrossingsByYear([
      row(2025, 'Korea'),
      row(2025, 'Korea', 'KR'),
      row(2025, 'Korea'),
      row(2025, 'Japan'),
    ]);
    expect(years.single.countries, const [
      CrossedCountry(code: 'KR', name: 'Korea'),
      CrossedCountry(code: 'JP', name: 'Japan'),
    ]);
  });

  test('a name seen earlier in the run is the same country', () {
    // The run is one country by code, whatever its sites are called, so the
    // uncoded site must match any of them, not only the first.
    for (final first in [
      row(2025, 'South Korea', 'KR'),
      row(2025, null, 'KR'),
    ]) {
      final years = countryCrossingsByYear([
        first,
        row(2025, 'Korea', 'KR'),
        row(2025, 'Korea'),
        row(2025, 'South Korea', 'KR'),
      ]);
      expect([for (final c in years.single.countries) c.code], ['KR']);
    }
  });

  test('the dive that ties two spellings together may come last', () {
    final south = row(2025, 'South Korea', 'KR');
    final codeOnly = row(2025, null, 'KR');
    final typed = row(2025, 'Korea');
    final geocoded = row(2025, 'Korea', 'KR');
    final japan = row(2025, 'Japan', 'JP');
    List<String?> codes(List<CountryCrossingRow> rows) => [
      for (final c in countryCrossingsByYear(rows).single.countries) c.code,
    ];

    expect(codes([south, typed, geocoded]), ['KR']);
    expect(codes([codeOnly, typed, geocoded]), ['KR']);
    expect(codes([typed, south, geocoded]), ['KR']);
    expect(codes([typed, south, typed, geocoded]), ['KR']);
    // Only dives in a row are tied together, never across another country.
    expect(codes([south, japan, typed, geocoded]), ['KR', 'JP', 'KR']);
  });

  test('a name from before the last border does not join two countries', () {
    final years = countryCrossingsByYear([
      row(2025, 'Congo', 'CD'),
      row(2025, 'Congo'),
      row(2025, 'Congo', 'CG'),
      row(2025, 'Congo'),
    ]);
    expect([for (final c in years.single.countries) c.code], ['CD', 'CG']);
  });

  test('a filler in the country field is no country', () {
    for (final filler in [
      'NA',
      'N/A',
      'N-A',
      'n.a.',
      'Unknown',
      'Unbekannt',
      '不明',
      'none',
      '-',
      '?',
      'null',
      'NaN',
      'not available',
      'N/D',
      'n.d.',
      'k.A.',
      'k. A.',
      'keine Angabe',
      'nicht verfügbar',
      'no disponible',
      'non disponible',
      'non disponibile',
      'niet beschikbaar',
      'n.v.t.',
      'não disponível',
      'nem elérhető',
      'nincs adat',
      'غير متوفر',
      'לא זמין',
      'なし',
      '无',
    ]) {
      expect(
        names([row(2025, 'Germany'), row(2025, filler), row(2025, 'Germany')]),
        {
          2025: ['Germany'],
        },
        reason: filler,
      );
    }
    // A stored code decides, whatever the text says.
    expect(names([row(2025, 'NA', 'NA')]), {
      2025: ['NA'],
    });
  });

  test('spellings of one country are one country', () {
    final years = countryCrossingsByYear([
      row(2025, 'Mexico', 'MX'),
      row(2025, 'México'),
      row(2025, null, 'mx'),
    ]);
    expect(years.single.countries, const [
      CrossedCountry(code: 'MX', name: 'Mexico'),
    ]);
  });

  test('a stored code without text has no name of its own', () {
    final years = countryCrossingsByYear([row(2025, null, 'eg')]);
    expect(years.single.countries, const [
      CrossedCountry(code: 'EG', name: null),
    ]);
  });

  test('an unrecognised country still counts, whatever its casing', () {
    final years = countryCrossingsByYear([
      row(2025, 'Germany'),
      row(2025, 'Atlantis'),
      row(2025, ' atlantis '),
      row(2025, 'Lemuria'),
      row(2025, 'Germany'),
    ]);
    expect(
      [for (final c in years.single.countries) (c.code, c.name)],
      [
        ('DE', 'Germany'),
        (null, 'Atlantis'),
        (null, 'Lemuria'),
        ('DE', 'Germany'),
      ],
    );
  });

  test('spellings of an unrecognised country are one country', () {
    expect(
      names([
        row(2025, 'Saint-Exemple'),
        row(2025, 'saint  exemple'),
        row(2025, 'The Saint Exémple'),
      ]),
      {
        2025: ['Saint-Exemple'],
      },
    );
  });

  test('years come oldest first even when the rows do not', () {
    expect(names([row(2025, 'Germany'), row(2024, 'Italy')]).keys, [
      2024,
      2025,
    ]);
  });

  test('copyWith replaces only what it is given', () {
    const country = CrossedCountry(code: 'DE', name: 'Germany');
    expect(
      country.copyWith(name: 'Deutschland'),
      const CrossedCountry(code: 'DE', name: 'Deutschland'),
    );
    const year = CountryCrossingYear(year: 2025, countries: [country]);
    expect(
      year.copyWith(year: 2026),
      const CountryCrossingYear(year: 2026, countries: [country]),
    );
  });
}
