import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/dive_sites/data/catalogue/local_site_catalogue_browse.dart';
import 'package:submersion/features/dive_sites/data/catalogue/site_catalogue_row_mapper.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_browse.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_catalogue_providers.dart';

CatalogueSite _record(
  String id,
  String name, {
  CatalogueKind kind = CatalogueKind.register,
  String? code = 'US',
  String? country = 'United States',
  String? region,
  String? locality,
  String? sea,
  double? maxDepth,
  List<String> typeIds = const [],
}) => CatalogueSite(
  id: id,
  name: name,
  kind: kind,
  countryCode: code,
  country: country,
  region: region,
  locality: locality,
  bodyOfWater: sea,
  maxDepth: maxDepth,
  typeIds: typeIds,
  source: 'osm',
);

final _records = [
  _record(
    'pinnacle',
    'Pinnacle Wreck',
    region: 'Florida',
    locality: 'Key Largo',
    sea: 'Straits of Florida',
    maxDepth: 30,
    typeIds: const ['wreck'],
  ),
  _record('pinta', 'pinta', region: 'Florida', sea: 'Gulf of Mexico'),
  _record('epave', 'Épave', region: 'Florida'),
  _record('percent', '100% Reef', region: 'Florida'),
  _record('underscore', 'under_score', region: 'Florida'),
  _record('doria', 'Andrea Doria', region: 'New Jersey'),
  _record('zenobia', 'Zenobia X'),
  _record('blank', 'Blank Region', region: ''),
  _record('lower', 'Lower Code', code: 'us', region: 'New Jersey'),
  _record(
    'heron',
    'Blue Heron Bridge',
    kind: CatalogueKind.site,
    region: 'Florida',
  ),
  _record(
    'dabab',
    'Abu Dabab',
    kind: CatalogueKind.site,
    code: 'EG',
    country: 'Egypt',
  ),
  _record('thistle', 'Thistlegorm', code: 'EG', country: 'Egypt'),
  _record('nowhere', 'Mystery A', code: null, country: null),
  _record('empty', 'Mystery B', code: '', country: null),
];

void main() {
  late LocalCacheDatabase db;
  late LocalSiteCatalogueBrowse browse;

  setUp(() async {
    db = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    await db.batch(
      (batch) => batch.insertAll(db.siteCatalogueEntries, [
        for (final record in _records) catalogueSiteToRow(record),
      ]),
    );
    browse = LocalSiteCatalogueBrowse(database: db);
  });

  tearDown(() => db.close());

  List<String> ids(List<CatalogueBrowseRecord> records) => [
    for (final record in records) record.id,
  ];

  test('counts the records of each kind apart', () async {
    expect(await browse.count(CatalogueKind.site), 2);
    expect(await browse.count(CatalogueKind.register), 12);
  });

  group('countries', () {
    test('lists a kind\'s countries by code with their counts, and the '
        'records without a country under "other"', () async {
      final countries = await browse.countries(CatalogueKind.register);

      expect(
        [for (final c in countries) (c.code, c.name, c.count)],
        [
          ('EG', 'Egypt', 1),
          ('US', 'United States', 9),
          (kCatalogueOther, null, 2),
        ],
      );
    });

    test('never counts the other kind', () async {
      final countries = await browse.countries(CatalogueKind.site);

      expect(
        [for (final c in countries) (c.code, c.count)],
        [('EG', 1), ('US', 1)],
      );
    });
  });

  group('regions', () {
    test('lists a country\'s regions by name, the records without one '
        'last', () async {
      final regions = await browse.regions(CatalogueKind.register, 'US');

      expect(
        [for (final r in regions) (r.region, r.count)],
        [('Florida', 5), ('New Jersey', 2), (null, 2)],
      );
    });

    test('a country whose records name no region has only the group '
        'without one', () async {
      final regions = await browse.regions(CatalogueKind.register, 'EG');

      expect([for (final r in regions) (r.region, r.count)], [(null, 1)]);
    });

    test('a country the catalogue does not hold has none', () async {
      expect(await browse.regions(CatalogueKind.register, 'ZZ'), isEmpty);
    });
  });

  group('records', () {
    test('of one region, by name ignoring case and accents', () async {
      final records = await browse.records(
        const CatalogueBrowseScope(
          kind: CatalogueKind.register,
          country: 'US',
          region: 'Florida',
        ),
      );

      expect(ids(records), [
        'percent',
        'epave',
        'pinnacle',
        'pinta',
        'underscore',
      ]);
    });

    test('of the group without a region', () async {
      final records = await browse.records(
        const CatalogueBrowseScope(
          kind: CatalogueKind.register,
          country: 'US',
          region: kCatalogueOther,
        ),
      );

      expect(ids(records), ['blank', 'zenobia']);
    });

    test('of a whole country, whatever case its code was stored in', () async {
      final records = await browse.records(
        const CatalogueBrowseScope(kind: CatalogueKind.register, country: 'US'),
      );

      expect(records, hasLength(9));
      expect(ids(records), contains('lower'));
      expect(ids(records), isNot(contains('heron')));
    });

    test('of the group without a country', () async {
      final records = await browse.records(
        const CatalogueBrowseScope(
          kind: CatalogueKind.register,
          country: kCatalogueOther,
        ),
      );

      expect(ids(records), ['nowhere', 'empty']);
    });

    test('carry what a row shows', () async {
      final records = await browse.records(
        const CatalogueBrowseScope(
          kind: CatalogueKind.register,
          country: 'US',
          region: 'Florida',
        ),
      );
      final pinnacle = records.singleWhere((r) => r.id == 'pinnacle');
      final pinta = records.singleWhere((r) => r.id == 'pinta');
      final epave = records.singleWhere((r) => r.id == 'epave');

      expect(pinnacle.name, 'Pinnacle Wreck');
      expect(pinnacle.place, 'Key Largo');
      expect(pinnacle.maxDepth, 30);
      expect(pinnacle.kind, CatalogueKind.register);
      expect(pinta.place, 'Gulf of Mexico', reason: 'no locality: the sea');
      expect(epave.place, isNull);
      expect(epave.maxDepth, isNull);
    });

    test('words narrow the list to the records matching every one', () async {
      const florida = CatalogueBrowseScope(
        kind: CatalogueKind.register,
        country: 'US',
        region: 'Florida',
      );

      expect(ids(await browse.records(florida, words: 'pin')), [
        'pinnacle',
        'pinta',
      ]);
      expect(ids(await browse.records(florida, words: 'PIN wreck')), [
        'pinnacle',
      ]);
      expect(await browse.records(florida, words: 'doria'), isEmpty);
    });

    test('a percent sign or an underscore in the words is taken as '
        'written', () async {
      const florida = CatalogueBrowseScope(
        kind: CatalogueKind.register,
        country: 'US',
        region: 'Florida',
      );

      // Unescaped, each would match every record: any text, and any
      // character before an "s" ("united states").
      expect(ids(await browse.records(florida, words: '%')), ['percent']);
      expect(ids(await browse.records(florida, words: '_s')), ['underscore']);
    });

    test('the country and the region a list is for narrow nothing, since '
        'every row has them', () async {
      const florida = CatalogueBrowseScope(
        kind: CatalogueKind.register,
        country: 'US',
        region: 'Florida',
      );

      // Both are in the search text of every record of the United States.
      expect(await browse.records(florida, words: 'united'), isEmpty);
      expect(await browse.records(florida, words: 'states'), isEmpty);
      // The list's own region, which one record also has in its sea.
      expect(ids(await browse.records(florida, words: 'flor')), ['pinnacle']);
    });

    test('words match a record\'s locality and its sea as well as its '
        'name', () async {
      const florida = CatalogueBrowseScope(
        kind: CatalogueKind.register,
        country: 'US',
        region: 'Florida',
      );

      expect(ids(await browse.records(florida, words: 'largo')), ['pinnacle']);
      expect(ids(await browse.records(florida, words: 'MÉXICO')), ['pinta']);
      expect(ids(await browse.records(florida, words: 'pin gulf')), ['pinta']);
    });

    test('in a list of a whole country a region\'s name narrows to its '
        'records, and the country\'s name to none', () async {
      const unitedStates = CatalogueBrowseScope(
        kind: CatalogueKind.register,
        country: 'US',
      );

      expect(ids(await browse.records(unitedStates, words: 'jersey')), [
        'doria',
        'lower',
      ]);
      expect(await browse.records(unitedStates, words: 'united'), isEmpty);
    });

    test('words match a record\'s island', () async {
      final islands = LocalCacheDatabase(
        NativeDatabase.memory(setup: registerAppSqlFunctions),
      );
      addTearDown(islands.close);
      await islands.batch(
        (batch) => batch.insertAll(islands.siteCatalogueEntries, [
          catalogueSiteToRow(
            const CatalogueSite(
              id: 'hilma',
              name: 'Hilma Hooker',
              kind: CatalogueKind.register,
              countryCode: 'BQ',
              country: 'Caribbean Netherlands',
              island: 'Bonaire',
              source: 'osm',
            ),
          ),
          catalogueSiteToRow(
            const CatalogueSite(
              id: 'charlie',
              name: 'Charlie Brown',
              kind: CatalogueKind.register,
              countryCode: 'BQ',
              country: 'Caribbean Netherlands',
              island: 'Sint Eustatius',
              source: 'osm',
            ),
          ),
        ]),
      );
      const scope = CatalogueBrowseScope(
        kind: CatalogueKind.register,
        country: 'BQ',
      );
      final read = LocalSiteCatalogueBrowse(database: islands);

      expect(ids(await read.records(scope, words: 'bonaire')), ['hilma']);
      expect(await read.records(scope, words: 'caribbean'), isEmpty);
    });
  });

  test(
    'a database that cannot be read answers as an empty catalogue',
    () async {
      // Every statement fails: the database cannot be opened.
      final broken = LocalCacheDatabase(
        NativeDatabase.memory(setup: (_) => throw StateError('unreadable')),
      );
      addTearDown(broken.close);
      final empty = LocalSiteCatalogueBrowse(database: broken);
      const scope = CatalogueBrowseScope(
        kind: CatalogueKind.register,
        country: 'US',
      );

      expect(await empty.count(CatalogueKind.register), 0);
      expect(await empty.countries(CatalogueKind.register), isEmpty);
      expect(await empty.regions(CatalogueKind.register, 'US'), isEmpty);
      expect(await empty.records(scope), isEmpty);
    },
  );

  group('CatalogueBrowseRecord.fromSite', () {
    test('names the place and the country, for a list that spans '
        'countries', () {
      final record = CatalogueBrowseRecord.fromSite(_records.first);

      expect(record.id, 'pinnacle');
      expect(record.place, 'Key Largo, United States');
      expect(record.maxDepth, 30);
    });

    test('leaves the place out when the record names none', () {
      final record = CatalogueBrowseRecord.fromSite(
        const CatalogueSite(id: 'x', name: 'X', source: 'osm'),
      );

      expect(record.place, isNull);
    });
  });

  test('each browse entity copies itself with a change', () {
    const country = CatalogueCountryCount(code: 'US', name: 'USA', count: 2);
    const region = CatalogueRegionCount(region: 'Florida', count: 2);
    const scope = CatalogueBrowseScope(
      kind: CatalogueKind.register,
      country: 'US',
    );
    const record = CatalogueBrowseRecord(
      id: 'a',
      name: 'A',
      kind: CatalogueKind.site,
    );

    expect(country.copyWith(), country);
    expect(country.copyWith(count: 3).count, 3);
    expect(
      region.copyWith(count: 5),
      const CatalogueRegionCount(region: 'Florida', count: 5),
    );
    expect(scope.copyWith(region: 'Florida').region, 'Florida');
    expect(scope.copyWith(region: 'Florida').country, 'US');
    expect(record.copyWith(maxDepth: 30).maxDepth, 30);
    expect(record.copyWith(maxDepth: 30).id, 'a');
  });

  test('the app reads the browser\'s lists from the local cache', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(
      container.read(siteCatalogueBrowseProvider),
      isA<LocalSiteCatalogueBrowse>(),
    );
  });

  test('a section knows the kind of record it lists', () {
    expect(CatalogueSection.sites.kind, CatalogueKind.site);
    expect(CatalogueSection.wrecks.kind, CatalogueKind.register);
    expect(CatalogueSection.lakes.kind, isNull);
  });
}
