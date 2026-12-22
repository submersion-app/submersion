import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_sites/domain/catalogue_gaps/catalogue_gap_field.dart';
import 'package:submersion/features/dive_sites/domain/catalogue_gaps/catalogue_pair.dart';
import 'package:submersion/features/dive_sites/domain/catalogue_gaps/catalogue_pairing.dart';
import 'package:submersion/features/dive_sites/domain/catalogue_gaps/catalogue_updates.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_catalogue_answers.dart';

/// Catalogue updates to values a linked site holds (issue #5218).
const _here = GeoPoint(12.0, -68.0);
const _far = GeoPoint(12.1, -68.0);
final _may = DateTime.utc(2026, 5, 1);
final _june = DateTime.utc(2026, 6, 1);

/// The June record: its depth was corrected from 18 m to 22 m.
CatalogueSite _record({
  CatalogueTrust trust = CatalogueTrust.verified,
  List<String> typeIds = const ['wreck'],
  String? country = 'Bonaire',
  GeoPoint? at = _here,
}) => CatalogueSite(
  id: 'rec',
  name: 'Hilma Hooker',
  location: at,
  maxDepth: 22,
  country: country,
  typeIds: typeIds,
  trust: trust,
  source: 'osm',
);

DiveSite _site({
  double? maxDepth = 18,
  String? country = 'Bonaire',
  GeoPoint? at = _here,
  Map<String, Object>? seen,
  DateTime? seenAt,
}) => DiveSite(
  id: 's1',
  name: 'Hilma Hooker',
  location: at,
  maxDepth: maxDepth,
  country: country,
  description: 'A wreck',
  catalogueId: 'rec',
  catalogueAnswers: SiteCatalogueAnswers.empty.withSeen(
    'rec',
    seenAt ?? _may,
    seen ??
        {
          'depth': [null, 18.0],
          'country': 'Bonaire',
        },
  ),
);

Map<CatalogueGapField, SiteFieldUpdate> _updates(
  DiveSite site, {
  CatalogueSite? record,
  Set<String> types = const {},
  DateTime? date,
}) => catalogueUpdatesFor(
  site,
  record: record ?? _record(),
  siteTypeIds: types,
  catalogueDate: date ?? _june,
);

void main() {
  test('a corrected depth the diver took arrives ticked', () {
    final update = _updates(_site())[CatalogueGapField.depth]!;
    expect(update.was, [null, 18.0]);
    expect(update.now, [null, 22.0]);
    expect(update.yours, [null, 18.0]);
    expect(update.startTicked, isTrue);
  });

  test('a value the diver typed arrives unticked', () {
    final update = _updates(_site(maxDepth: 20))[CatalogueGapField.depth]!;
    expect(update.startTicked, isFalse);
  });

  test('no seen, no update', () {
    final site = _site().copyWith(catalogueAnswers: SiteCatalogueAnswers.empty);
    expect(_updates(site), isEmpty);
  });

  test('an older catalogue offers nothing', () {
    expect(_updates(_site(seenAt: _june), date: _may), isEmpty);
    expect(
      catalogueUpdatesFor(
        _site(),
        record: _record(),
        siteTypeIds: const {},
        catalogueDate: null,
      ),
      isEmpty,
    );
  });

  test('a value equal to the new one, or empty, is no update', () {
    expect(_updates(_site(maxDepth: 22)), isEmpty);
    // An empty depth is a gap, offered by the gap rules.
    expect(_updates(_site(maxDepth: null)), isEmpty);
  });

  test('a position is never an update', () {
    final site = _site(
      seen: {
        'depth': [null, 22.0],
        'position': [11.0, -67.0],
      },
    );
    expect(_updates(site), isEmpty);
    expect(siteCatalogueSeenValues(_record()).containsKey('position'), isFalse);
  });

  test('a place field away from the record\'s place is not offered', () {
    final moved = _site(
      at: _far,
      country: 'Curacao',
      seen: {
        'depth': [null, 18.0],
        'country': 'Curacao',
      },
    );
    final updates = _updates(moved, record: _record(country: 'Bonaire'));
    expect(updates.keys, [CatalogueGapField.depth]);
  });

  test('a type the diver added does not untick', () {
    final site = _site(
      seen: {
        'siteTypes': ['reef'],
      },
    );
    final update = _updates(
      site,
      types: {'reef', 'night'},
    )[CatalogueGapField.siteTypes]!;
    // Only the types the record ever stated count as the diver's value.
    expect(update.yours, ['reef']);
    expect(update.was, ['reef']);
    expect(update.now, ['wreck']);
    expect(update.startTicked, isTrue);
  });

  test('siteTypesAfterUpdate adds the new and drops only the old', () {
    expect(
      siteTypesAfterUpdate(
        current: {'reef', 'night'},
        was: const ['reef'],
        now: const ['wreck'],
      ),
      {'night', 'wreck'},
    );
  });

  test('a body of water the fill wrote in another language is recognised', () {
    final site = _site(
      seen: {
        'bodyOfWater': 'Caribbean Sea',
        'bodyOfWaterShown': 'Karibisches Meer',
      },
    ).copyWith(bodyOfWater: 'Karibisches Meer');
    const record = CatalogueSite(
      id: 'rec',
      name: 'Hilma Hooker',
      location: _here,
      bodyOfWater: 'Bonaire Sea',
      trust: CatalogueTrust.verified,
      source: 'osm',
    );
    final update = catalogueUpdatesFor(
      site,
      record: record,
      siteTypeIds: const {},
      catalogueDate: _june,
    )[CatalogueGapField.bodyOfWater]!;
    expect(update.startTicked, isTrue);
  });

  test('siteCatalogueSeenValues holds each stated field canonically', () {
    const record = CatalogueSite(
      id: 'rec',
      name: 'X',
      location: _here,
      minDepth: 5,
      maxDepth: 22,
      country: ' Bonaire ',
      typeIds: ['wreck', 'reef'],
      entryMethods: [EntryMethod.shore, EntryMethod.boat],
      website: 'https://example.com',
      trust: CatalogueTrust.verified,
      source: 'osm',
    );
    expect(siteCatalogueSeenValues(record), {
      'depth': [5.0, 22.0],
      'country': 'Bonaire',
      'siteTypes': ['reef', 'wreck'],
      'entry': ['boat', 'shore'],
      'website': 'https://example.com',
    });
  });

  group('pairing', () {
    List<CataloguePair> pairs(DiveSite site, CatalogueSite record) =>
        pairSitesWithCatalogue(
          sites: [site],
          sitesWithTypes: const {},
          claimed: {record.id},
          candidates: PairingCandidates(linkedRecords: {site.id: record}),
          catalogueDate: _june,
        );

    test('a linked site with an update is listed', () {
      final pair = pairs(_site(), _record(typeIds: const [])).single;
      expect(pair.fields, isEmpty);
      expect(pair.hasUpdates, isTrue);
      expect(pair.updates.keys, [CatalogueGapField.depth]);
      expect(pair.preTicked, isTrue);
    });

    test('an update makes a new key', () {
      final before = pairs(
        _site(maxDepth: 20),
        _record(typeIds: const []),
      ).single;
      final again = pairSitesWithCatalogue(
        sites: [_site(maxDepth: 20)],
        sitesWithTypes: const {},
        claimed: const {'rec'},
        candidates: const PairingCandidates(
          linkedRecords: {
            's1': CatalogueSite(
              id: 'rec',
              name: 'Hilma Hooker',
              location: _here,
              maxDepth: 25,
              country: 'Bonaire',
              trust: CatalogueTrust.verified,
              source: 'osm',
            ),
          },
        ),
        catalogueDate: _june,
      ).single;
      expect(again.key, isNot(before.key));
    });

    test("a researched record's update is not pre-ticked", () {
      final pair = pairs(
        _site(),
        _record(trust: CatalogueTrust.researched, typeIds: const []),
      ).single;
      expect(pair.updates[CatalogueGapField.depth]!.startTicked, isTrue);
      expect(pair.preTicked, isFalse);
      // Nor is it ticked in the comparison: the diver ticks it themselves.
      expect(pair.tickedUpdates, isEmpty);
    });

    test('a pair whose only update starts unticked is not pre-ticked', () {
      final pair = pairs(
        _site(maxDepth: 20),
        _record(typeIds: const []),
      ).single;
      expect(pair.preTicked, isFalse);
    });
  });

  group('review fixes', () {
    test('a sure pair that only links is still pre-ticked', () {
      const site = DiveSite(id: 'u1', name: 'Hilma Hooker', location: _here);
      final pair = CataloguePair(
        site: site,
        record: _record(typeIds: const []),
        kind: CataloguePairKind.sure,
        fields: const {},
      );
      expect(pair.preTicked, isTrue);
    });

    test('pairs with equal updates are equal', () {
      CataloguePair make() => pairSitesWithCatalogue(
        sites: [_site()],
        sitesWithTypes: const {},
        claimed: const {'rec'},
        candidates: PairingCandidates(
          linkedRecords: {'s1': _record(typeIds: const [])},
        ),
        catalogueDate: _june,
      ).single;
      expect(make(), make());
    });

    test('an answer that leaves the sea alone keeps its shown name', () {
      const record = CatalogueSite(
        id: 'rec',
        name: 'Hilma Hooker',
        location: _here,
        bodyOfWater: 'Caribbean Sea',
        description: 'A wreck',
        trust: CatalogueTrust.verified,
        source: 'osm',
      );
      final answers = SiteCatalogueAnswers.empty.withSeen('rec', _may, {
        'bodyOfWater': 'Caribbean Sea',
        'bodyOfWaterShown': 'Karibisches Meer',
      });
      final next = siteAnswersSeeing(
        answers,
        record,
        linking: false,
        catalogueDate: _june,
      );
      expect(next.seen['rec']!.values['bodyOfWaterShown'], 'Karibisches Meer');
      // A changed sea drops the old shown name.
      final moved = siteAnswersSeeing(
        answers,
        const CatalogueSite(
          id: 'rec',
          name: 'Hilma Hooker',
          location: _here,
          bodyOfWater: 'Bonaire Sea',
          trust: CatalogueTrust.verified,
          source: 'osm',
        ),
        linking: false,
        catalogueDate: _june,
      );
      expect(
        moved.seen['rec']!.values.containsKey('bodyOfWaterShown'),
        isFalse,
      );
    });
  });
}
