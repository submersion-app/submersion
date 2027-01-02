import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart' show AppDatabase;
import 'package:submersion/core/services/geocoding/place_lookup.dart';
import 'package:submersion/core/services/geocoding/water_evidence.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_classification_repository.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

import '../../../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late SiteRepository sites;

  setUp(() async {
    db = await setUpTestDatabase();
    sites = SiteRepository();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  const found = PlaceLookup(
    country: 'Switzerland',
    region: 'Lucerne',
    locality: 'Weggis',
    bodyOfWater: 'Lake Lucerne',
  );

  Future<void> clearSyncRecords(String siteId) =>
      (db.delete(db.syncRecords)..where((t) => t.recordId.equals(siteId))).go();

  Future<int> pendingCount(String siteId) async => (await (db.select(
    db.syncRecords,
  )..where((t) => t.recordId.equals(siteId))).get()).length;

  test('fills only the empty columns and reports a change', () async {
    await sites.createSite(
      const DiveSite(
        id: 's1',
        name: 'Hertenstein',
        country: 'Schweiz',
        rating: 4,
        location: GeoPoint(47.027631, 8.400640),
      ),
    );

    final changed = await sites.applyLocationDetails(
      's1',
      found,
      overwrite: false,
    );

    expect(changed, isTrue);
    final stored = await sites.getSiteById('s1');
    expect(stored!.country, 'Schweiz', reason: 'filled values are kept');
    expect(stored.region, 'Lucerne');
    expect(stored.city, 'Weggis');
    expect(stored.bodyOfWater, 'Lake Lucerne');
    expect(stored.rating, 4, reason: 'unrelated columns untouched');
  });

  test('marks the site pending for sync when it changed', () async {
    await sites.createSite(const DiveSite(id: 's2', name: 'n'));
    await clearSyncRecords('s2');

    await sites.applyLocationDetails('s2', found, overwrite: false);

    expect(await pendingCount('s2'), greaterThan(0));
  });

  test('writes nothing and reports no change when all filled', () async {
    await sites.createSite(
      const DiveSite(
        id: 's3',
        name: 'n',
        country: 'a',
        countryCode: 'CH',
        region: 'b',
        city: 'c',
        bodyOfWater: 'd',
      ),
    );
    final before = await sites.getSiteById('s3');
    await clearSyncRecords('s3');

    final changed = await sites.applyLocationDetails(
      's3',
      found,
      overwrite: false,
    );

    expect(changed, isFalse);
    expect(await sites.getSiteById('s3'), before);
    expect(await pendingCount('s3'), 0, reason: 'no write, no sync record');
  });

  test('returns false for an unknown site', () async {
    expect(
      await sites.applyLocationDetails('nope', found, overwrite: false),
      isFalse,
    );
  });

  group('overwrite', () {
    test('replaces filled columns and marks the site pending', () async {
      await sites.createSite(
        const DiveSite(
          id: 'o1',
          name: 'Hertenstein',
          country: 'Schweiz',
          region: 'Luzern',
          city: 'Weggis',
          bodyOfWater: 'Vierwaldstattersee',
          rating: 4,
          location: GeoPoint(47.027631, 8.400640),
        ),
      );
      await clearSyncRecords('o1');

      final changed = await sites.applyLocationDetails(
        'o1',
        found,
        overwrite: true,
      );

      expect(changed, isTrue);
      final stored = await sites.getSiteById('o1');
      expect(stored!.country, 'Switzerland');
      expect(stored.region, 'Lucerne');
      expect(stored.city, 'Weggis');
      expect(stored.bodyOfWater, 'Lake Lucerne');
      expect(stored.rating, 4, reason: 'unrelated columns untouched');
      expect(await pendingCount('o1'), greaterThan(0));
    });

    test('writes nothing when the lookup matches what is stored', () async {
      await sites.createSite(
        const DiveSite(
          id: 'o2',
          name: 'n',
          country: 'Switzerland',
          countryCode: 'CH',
          region: 'Lucerne',
          city: 'Weggis',
          bodyOfWater: 'Lake Lucerne',
        ),
      );
      final before = await sites.getSiteById('o2');
      await clearSyncRecords('o2');

      final changed = await sites.applyLocationDetails(
        'o2',
        found,
        overwrite: true,
      );

      expect(changed, isFalse);
      expect(await sites.getSiteById('o2'), before);
      expect(await pendingCount('o2'), 0);
    });

    test('keeps a column the lookup could not resolve', () async {
      await sites.createSite(
        const DiveSite(id: 'o3', name: 'n', region: 'Luzern', city: 'Weggis'),
      );

      await sites.applyLocationDetails(
        'o3',
        const PlaceLookup(country: 'Switzerland'),
        overwrite: true,
      );

      final stored = await sites.getSiteById('o3');
      expect(stored!.country, 'Switzerland');
      expect(stored.region, 'Luzern', reason: 'not found, so not cleared');
      expect(stored.city, 'Weggis');
    });
  });

  test('stores the geocoder country code (issue #4426)', () async {
    await sites.createSite(
      const DiveSite(
        id: 's2',
        name: 'Munseom',
        location: GeoPoint(33.22, 126.56),
      ),
    );

    final changed = await sites.applyLocationDetails(
      's2',
      const PlaceLookup(country: 'South Korea', countryCode: 'KR'),
      overwrite: false,
    );

    expect(changed, isTrue);
    final site = (await sites.getSiteById('s2'))!;
    expect(site.country, 'South Korea');
    expect(site.countryCode, 'KR');
  });

  group('onlyAt (issue #4992)', () {
    Future<void> seedAt(GeoPoint point) =>
        sites.createSite(DiveSite(id: 'm', name: 'Moved', location: point));

    test('writes when the site is still at the looked-up point', () async {
      await seedAt(const GeoPoint(47.0, 8.4));

      final changed = await sites.applyLocationDetails(
        'm',
        found,
        overwrite: false,
        onlyAt: const GeoPoint(47.0, 8.4),
      );

      expect(changed, isTrue);
      expect((await sites.getSiteById('m'))!.city, 'Weggis');
    });

    test('writes nothing to a site that has moved since', () async {
      // The lookup answered for 47.0, 8.4; a sync moved the site meanwhile.
      await seedAt(const GeoPoint(46.0, 7.0));
      await clearSyncRecords('m');

      final changed = await sites.applyLocationDetails(
        'm',
        found,
        overwrite: false,
        onlyAt: const GeoPoint(47.0, 8.4),
      );

      expect(changed, isFalse);
      final stored = await sites.getSiteById('m');
      expect(stored!.country, isNull);
      expect(stored.city, isNull);
      expect(await pendingCount('m'), 0, reason: 'no write, no sync');
    });
  });

  group('water type (issue #6387)', () {
    PlaceLookup water({bool contained = true}) => PlaceLookup(
      water: WaterEvidence(
        type: WaterType.salt,
        isSea: true,
        contained: contained,
        confirmed: contained,
      ),
    );

    test('an empty one is filled when the position is sure', () async {
      await sites.createSite(const DiveSite(id: 'w1', name: 'n'));
      await clearSyncRecords('w1');

      expect(
        await sites.applyLocationDetails('w1', water(), overwrite: false),
        isTrue,
      );
      expect((await sites.getSiteById('w1'))!.waterType, WaterType.salt);
      expect(await pendingCount('w1'), greaterThan(0));
    });

    test('a recorded one is never replaced, even by a refresh', () async {
      await sites.createSite(
        const DiveSite(id: 'w2', name: 'n', waterType: WaterType.fresh),
      );

      expect(
        await sites.applyLocationDetails('w2', water(), overwrite: true),
        isFalse,
      );
      expect((await sites.getSiteById('w2'))!.waterType, WaterType.fresh);
    });

    test('a refresh of the place names does not fill an empty one', () async {
      await sites.createSite(const DiveSite(id: 'w5', name: 'n'));

      expect(
        await sites.applyLocationDetails('w5', water(), overwrite: true),
        isFalse,
      );
      expect((await sites.getSiteById('w5'))!.waterType, isNull);
    });

    test('an unsure one is left empty', () async {
      await sites.createSite(const DiveSite(id: 'w3', name: 'n'));

      expect(
        await sites.applyLocationDetails(
          'w3',
          water(contained: false),
          overwrite: false,
        ),
        isFalse,
      );
      expect((await sites.getSiteById('w3'))!.waterType, isNull);
    });

    test('a pool in reach of the sea is left empty', () async {
      await sites.createSite(const DiveSite(id: 'w4', name: 'n'));
      await SiteClassificationRepository().replaceTypes('w4', ['pool']);

      expect(
        await sites.applyLocationDetails('w4', water(), overwrite: false),
        isFalse,
      );
      expect((await sites.getSiteById('w4'))!.waterType, isNull);
    });
  });
}
