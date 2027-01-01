import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/lake_map/domain/services/lake_country_groups.dart';

import '../presentation/lake_map_fixtures.dart';

void main() {
  String nameOf(String code) => switch (code) {
    'CH' => 'Schweiz',
    'AT' => 'Österreich',
    'DE' => 'Deutschland',
    _ => code,
  };

  test('groups the waters by country, countries and lakes by name', () {
    final groups = groupLakesByCountry([
      lakeWater(id: 'ch-zuger', name: 'Zugersee'),
      lakeWater(id: 'at-worther', name: 'Wörthersee', country: 'AT'),
      lakeWater(id: 'ch-ageri', name: 'Ägerisee'),
      lakeWater(id: 'de-bodensee', name: 'Bodensee', country: 'DE'),
      lakeWater(id: 'at-attersee', name: 'Attersee', country: 'AT'),
    ], nameOf);

    expect([for (final g in groups) g.code], ['DE', 'AT', 'CH']);
    expect(
      [for (final g in groups) g.name],
      ['Deutschland', 'Österreich', 'Schweiz'],
    );
    expect(
      [for (final w in groups[1].waters) w.name],
      ['Attersee', 'Wörthersee'],
    );
    // The accent folds like the rest of the app's lists: Ä sorts with A.
    expect(
      [for (final w in groups[2].waters) w.name],
      ['Ägerisee', 'Zugersee'],
    );
  });

  test('a country new to the app groups under its code', () {
    final groups = groupLakesByCountry([
      lakeWater(id: 'xk-lake', name: 'Lake', country: 'XK'),
      lakeWater(id: 'ch-test'),
    ], nameOf);
    expect([for (final g in groups) g.name], ['Schweiz', 'XK']);
  });

  test('two countries with one name keep apart, ordered by code', () {
    final groups = groupLakesByCountry([
      lakeWater(id: 'zz-a', name: 'A', country: 'ZZ'),
      lakeWater(id: 'yy-b', name: 'B', country: 'YY'),
    ], (_) => 'Same');
    expect([for (final g in groups) g.code], ['YY', 'ZZ']);
  });

  test('a border lake is in the group of each of its countries', () {
    final groups = groupLakesByCountry([
      lakeWater(
        id: 'ch-bodensee',
        name: 'Bodensee',
        otherCountries: ['DE', 'AT'],
      ),
      lakeWater(id: 'de-ammersee', name: 'Ammersee', country: 'DE'),
    ], nameOf);
    expect(
      {
        for (final g in groups) g.code: [for (final w in g.waters) w.name],
      },
      {
        'DE': ['Ammersee', 'Bodensee'],
        'AT': ['Bodensee'],
        'CH': ['Bodensee'],
      },
    );
  });

  test('no waters, no groups', () {
    expect(groupLakesByCountry(const [], nameOf), isEmpty);
  });

  group('searchLakeGroups', () {
    final groups = groupLakesByCountry([
      lakeWater(id: 'ch-zurich', name: 'Zürichsee'),
      lakeWater(id: 'ch-thun', name: 'Thunersee'),
      lakeWater(id: 'at-atter', name: 'Attersee', country: 'AT'),
    ], nameOf);

    List<String> found(String query) => [
      for (final g in searchLakeGroups(groups, query))
        for (final w in g.waters) '${g.code} ${w.name}',
    ];

    test('an empty search finds everything', () {
      expect(searchLakeGroups(groups, '  '), same(groups));
    });

    test('finds lakes by name, whatever the case and accents', () {
      expect(found(' ZURICH '), ['CH Zürichsee']);
    });

    test('finds every lake of a country by its name', () {
      expect(found('osterr'), ['AT Attersee']);
      expect(found('schweiz'), ['CH Thunersee', 'CH Zürichsee']);
    });

    test('nothing found is no group', () {
      expect(found('xyz'), isEmpty);
    });

    group('by several words', () {
      final french = groupLakesByCountry([
        lakeWater(id: 'fr-gerardmer', name: 'Lac de Gérardmer', country: 'FR'),
        lakeWater(id: 'fr-annecy', name: "Lac d'Annecy", country: 'FR'),
        lakeWater(id: 'ch-zurich', name: 'Zürichsee'),
      ], (code) => code == 'FR' ? 'Frankreich' : nameOf(code));

      List<String> foundIn(String query) => [
        for (final g in searchLakeGroups(french, query))
          for (final w in g.waters) '${g.code} ${w.name}',
      ];

      test('finds a lake that holds every word, in any order and with '
          'other words between', () {
        expect(foundIn('lac gerardmer'), ['FR Lac de Gérardmer']);
        expect(foundIn('annecy  LAC'), ["FR Lac d'Annecy"]);
      });

      test('a word of the lake and a word of its country find that lake', () {
        expect(foundIn('gerardmer frankreich'), ['FR Lac de Gérardmer']);
        expect(foundIn('frankreich lac'), [
          "FR Lac d'Annecy",
          'FR Lac de Gérardmer',
        ]);
      });

      test('a word that neither the lake nor its country holds finds '
          'nothing', () {
        expect(foundIn('lac xyz'), isEmpty);
        expect(foundIn('zurich frankreich'), isEmpty);
      });
    });

    test('finds every lake of a country it is told the search names', () {
      // "Suisse" is in no name here: the caller read it as Switzerland.
      expect(
        [
          for (final g in searchLakeGroups(
            groups,
            'suisse',
            countryCodes: const {'CH'},
          ))
            for (final w in g.waters) '${g.code} ${w.name}',
        ],
        ['CH Thunersee', 'CH Zürichsee'],
      );
    });
  });
}
