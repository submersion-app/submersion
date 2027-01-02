import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/universal_import/data/models/import_enums.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_dive_mapper.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_raw_types.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_reference_mapper.dart';
import 'package:submersion/features/universal_import/data/services/divinglog_site_keys.dart';

DivingLogLogbook _book(
  List<DivingLogRawDive> dives, {
  List<DivingLogRawPlace> places = const [
    DivingLogRawPlace(id: 10, place: 'Reef'),
  ],
}) => DivingLogLogbook(
  dives: dives,
  capabilities: const DivingLogCapabilities(tables: {}, columns: {}),
  placesById: {for (final p in places) p.id: p},
  cityNamesById: const {1: 'North', 2: 'South'},
  countryNamesById: const {1: 'Oneland', 2: 'Twoland'},
);

DivingLogRawDive _dive(
  int id, {
  int? placeId = 10,
  int? cityId,
  int? countryId,
  String? place,
  String? city,
  String? country,
}) => DivingLogRawDive(
  id: id,
  uuid: 'uuid-$id',
  diveDate: '2024-06-01',
  entryTime: '09:0$id',
  placeId: placeId,
  cityId: cityId,
  countryId: countryId,
  place: place,
  city: city,
  country: country,
);

Map<String, dynamic> _onlySite(DivingLogLogbook book) =>
    DivingLogReferenceMapper.sites(book).values.single;

void main() {
  group('dives at one Place row share a site (#6233)', () {
    test('when their city differs, named by the most common one', () {
      final site = _onlySite(
        _book([
          _dive(1, cityId: 1, countryId: 1),
          _dive(2, cityId: 2, countryId: 1),
          _dive(3, cityId: 2, countryId: 1),
        ]),
      );
      expect(site['name'], 'Reef');
      expect(site['region'], 'South');
      expect(site['country'], 'Oneland');
    });

    test('when their country differs, with a city of that country', () {
      final site = _onlySite(
        _book([
          _dive(1, cityId: 1, countryId: 1),
          _dive(2, cityId: 2, countryId: 2),
          _dive(3, countryId: 2),
        ]),
      );
      expect(site['country'], 'Twoland');
      expect(site['region'], 'South');
    });

    test('when only one of them names a city', () {
      final site = _onlySite(
        _book([_dive(1, countryId: 1), _dive(2, countryId: 1, cityId: 1)]),
      );
      expect(site['region'], 'North');
    });

    test('and a tie goes to the country the Place row names', () {
      final site = _onlySite(
        _book(
          [_dive(1, countryId: 1), _dive(2, countryId: 2)],
          places: const [
            DivingLogRawPlace(id: 10, place: 'Reef', countryId: 2),
          ],
        ),
      );
      expect(site['country'], 'Twoland');
    });

    test('and every dive links it', () {
      final payload = DivingLogDiveMapper.toPayload(
        _book([
          _dive(1, cityId: 1, countryId: 1),
          _dive(2, cityId: 2, countryId: 2),
          _dive(3),
        ]),
      );
      final site = payload.entitiesOf(ImportEntityType.sites).single;
      expect([
        for (final d in payload.entitiesOf(ImportEntityType.dives))
          d['site']['uddfId'],
      ], everyElement(site['uddfId']));
    });

    test('when the row has coordinates but no name', () {
      final book = _book(
        [_dive(1, cityId: 1), _dive(2, cityId: 2), _dive(3, cityId: 2)],
        places: const [DivingLogRawPlace(id: 10, latitude: 12, longitude: 34)],
      );
      expect(_onlySite(book)['region'], 'South');
    });
  });

  test('a row without a name is a site per name its dives give it', () {
    final book = _book(
      [
        _dive(1, place: 'Reef'),
        _dive(2, place: 'reef', cityId: 1),
        _dive(3, place: 'Wall'),
        _dive(4),
      ],
      places: const [DivingLogRawPlace(id: 10, latitude: 12, longitude: 34)],
    );
    final sites = DivingLogReferenceMapper.sites(book);
    expect(sites.values.map((s) => s['name']), ['Reef', 'Wall']);
    expect(sites.values.map((s) => s['latitude']), [12, 12]);
    final keys = DivingLogSiteKeys(book);
    expect(keys.keyFor(book.dives[1]), keys.keyFor(book.dives[0]));
    expect(keys.keyFor(book.dives[3]), keys.keyFor(book.dives[0]));
  });

  test('a dive that names only a city does not join a site elsewhere', () {
    final book = _book(
      [
        _dive(1, cityId: 1, countryId: 1),
        _dive(2, cityId: 1, countryId: 1),
        _dive(3, cityId: 2, countryId: 1),
        _dive(4, placeId: null, city: 'South', country: 'Oneland'),
      ],
      places: const [DivingLogRawPlace(id: 10, latitude: 12, longitude: 34)],
    );
    final own = DivingLogSiteKeys(book).locationOf(book.dives[3]);
    expect(own.city, 'South');
    expect(DivingLogReferenceMapper.sites(book), hasLength(2));
  });

  group('two rows with coordinates alone, in one city,', () {
    final book = _book(
      [
        _dive(1, cityId: 1, countryId: 1),
        _dive(2),
        _dive(3, placeId: 11, cityId: 1, countryId: 1),
        _dive(4, placeId: 11),
        _dive(5, placeId: null, city: 'North', country: 'Oneland'),
      ],
      places: const [
        DivingLogRawPlace(id: 10, latitude: 28.5, longitude: 34.5),
        DivingLogRawPlace(id: 11, latitude: 27.9, longitude: 34.3),
      ],
    );

    test('stay two sites, each with its own position', () {
      final keys = DivingLogSiteKeys(book);
      final sites = DivingLogReferenceMapper.sites(book);
      expect(
        [for (final d in book.dives) sites[keys.keyFor(d)]!['latitude']],
        [28.5, 28.5, 27.9, 27.9, null],
      );
    });

    test('have names of their own, so a later import tells them apart', () {
      final names = [
        for (final site in DivingLogReferenceMapper.sites(book).values)
          site['name'] as String,
      ];
      expect(names, hasLength(3));
      expect(names.toSet(), hasLength(3));
      expect(names, everyElement(startsWith('North')));
      expect(names, contains('North'));
    });
  });

  test('a row with coordinates alone is named by its city', () {
    final book = _book(
      [_dive(1, cityId: 1)],
      places: const [DivingLogRawPlace(id: 10, latitude: 12, longitude: 34)],
    );
    expect(_onlySite(book)['name'], 'North');
  });

  test('two Place rows with the same names stay one site', () {
    final book = _book(
      [
        _dive(1, cityId: 1, countryId: 1),
        _dive(2, placeId: 11, cityId: 1, countryId: 1),
      ],
      places: const [
        DivingLogRawPlace(id: 10, place: 'Reef'),
        DivingLogRawPlace(id: 11, place: 'reef', maxDepthMeters: 20),
      ],
    );
    expect(_onlySite(book)['maxDepth'], 20);
  });

  test('two Place rows of one name in different countries stay apart', () {
    final book = _book(
      [_dive(1, countryId: 1), _dive(2, placeId: 11, countryId: 2)],
      places: const [
        DivingLogRawPlace(id: 10, place: 'Reef'),
        DivingLogRawPlace(id: 11, place: 'Reef'),
      ],
    );
    expect(DivingLogReferenceMapper.sites(book), hasLength(2));
  });

  group('a dive without a usable Place row', () {
    test('goes by its own text', () {
      final book = _book([
        _dive(1, placeId: null, place: 'Wall', city: 'North'),
        _dive(2, placeId: 99, place: 'Wall', city: 'South'),
      ]);
      expect(DivingLogSiteKeys(book).keyFor(book.dives[0]), isNotNull);
      expect(
        DivingLogSiteKeys(book).keyFor(book.dives[0]),
        isNot(DivingLogSiteKeys(book).keyFor(book.dives[1])),
      );
    });

    test('stays out of a site in another country, even when a dive there '
        'names its own', () {
      final book = _book([
        _dive(1, countryId: 1),
        _dive(2, countryId: 1),
        _dive(3, countryId: 2),
        _dive(4, placeId: null, place: 'Reef', country: 'Twoland'),
        _dive(5, placeId: null, place: 'Reef', country: 'Oneland'),
      ]);
      final keys = DivingLogSiteKeys(book);
      final shared = keys.keyFor(book.dives[0]);
      expect(keys.keyFor(book.dives[2]), shared);
      expect(keys.locationOf(book.dives[3]).country, 'Twoland');
      expect(keys.keyFor(book.dives[3]), isNot(shared));
      expect(keys.keyFor(book.dives[4]), shared);
    });

    for (final spelling in ['Egypt ', '\u00c4gypten']) {
      test('a country spelled "$spelling" is no other country', () {
        final book = _book([
          _dive(1, country: 'Egypt'),
          _dive(2, country: 'Egypt'),
          _dive(3, country: spelling),
          _dive(4, placeId: null, place: 'Reef', country: spelling),
        ]);
        final keys = DivingLogSiteKeys(book);
        expect(keys.keyFor(book.dives[3]), keys.keyFor(book.dives[0]));
      });
    }

    test('joins the shared site under any spelling its dives use', () {
      final book = _book([
        _dive(1, cityId: 1),
        _dive(2, cityId: 2),
        _dive(3, cityId: 2),
        _dive(4, placeId: null, place: 'Reef', city: 'North'),
        _dive(5, placeId: null, place: 'Reef', city: 'South'),
      ]);
      final site = _onlySite(book);
      expect(site['region'], 'South');
    });
  });
}
