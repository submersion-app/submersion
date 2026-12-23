import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart'
    show AppDatabase, DiveSitesCompanion, DiversCompanion;
import 'package:submersion/features/dive_sites/data/repositories/site_feature_repository.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/watch_companion/data/services/watch_site_catalog_builder.dart';

import '../../../helpers/test_database.dart';

/// The site list the phone sends the watch (issue #637, spec 2d).
void main() {
  late AppDatabase db;
  late SiteRepository sites;
  late SiteFeatureRepository features;
  final created = DateTime.utc(2026, 7, 1).millisecondsSinceEpoch;

  WatchSiteCatalogBuilder builder() =>
      WatchSiteCatalogBuilder(sites: sites, features: features);

  setUp(() async {
    db = await setUpTestDatabase();
    sites = SiteRepository();
    features = SiteFeatureRepository();
    for (final id in ['a', 'b']) {
      await db
          .into(db.divers)
          .insert(
            DiversCompanion.insert(
              id: id,
              name: id,
              createdAt: created,
              updatedAt: created,
            ),
          );
    }
  });

  tearDown(() => tearDownTestDatabase());

  test('an empty logbook gives an empty list with a stable hash', () async {
    final first = await builder().build(diverId: 'a');
    final second = await builder().build(diverId: 'a');

    expect(first.sites, isEmpty);
    expect(first.hash, second.hash);
  });

  test('a site with a position comes through with its bearing', () async {
    await sites.createSite(
      const DiveSite(
        id: 's1',
        diverId: 'a',
        name: 'Octopus Hole',
        location: GeoPoint(47.61, -122.31),
        shoreBearingDeg: 275,
      ),
    );

    final site = (await builder().build(diverId: 'a')).sites.single;

    expect(site.id, 's1');
    expect(site.name, 'Octopus Hole');
    expect(site.position, const GeoPoint(47.61, -122.31));
    expect(site.shoreBearingDeg, 275);
    expect(site.features, isEmpty);
  });

  test('a site with no position is left out', () async {
    await sites.createSite(
      const DiveSite(id: 's1', diverId: 'a', name: 'Somewhere'),
    );
    await sites.createSite(
      const DiveSite(
        id: 's2',
        diverId: 'a',
        name: 'Reef',
        location: GeoPoint(1, 2),
      ),
    );

    final catalog = await builder().build(diverId: 'a');

    expect(catalog.sites.map((s) => s.id), ['s2']);
  });

  test("a site's map points come with their type names", () async {
    await sites.createSite(
      const DiveSite(
        id: 's1',
        diverId: 'a',
        name: 'Reef',
        location: GeoPoint(1, 2),
      ),
    );
    await features.addFeature(
      siteId: 's1',
      typeName: 'mooring',
      latitude: 1.001,
      longitude: 2.001,
      name: 'North mooring',
    );
    await features.addFeature(
      siteId: 's1',
      typeName: 'wreck',
      latitude: 1.002,
      longitude: 2.002,
    );

    final site = (await builder().build(diverId: 'a')).sites.single;

    expect(site.features, hasLength(2));
    expect(site.features.map((f) => f.type).toSet(), {'mooring', 'wreck'});
    final mooring = site.features.firstWhere((f) => f.type == 'mooring');
    expect(mooring.name, 'North mooring');
    expect(mooring.position, const GeoPoint(1.001, 2.001));
    expect(site.features.firstWhere((f) => f.type == 'wreck').name, '');
  });

  test("another diver's private site is not this diver's", () async {
    await sites.createSite(
      const DiveSite(
        id: 's1',
        diverId: 'b',
        name: 'Theirs',
        location: GeoPoint(1, 2),
      ),
    );

    expect((await builder().build(diverId: 'a')).sites, isEmpty);
    expect((await builder().build(diverId: 'b')).sites, hasLength(1));
  });

  test(
    'a changed bearing changes the hash, an unchanged list does not',
    () async {
      await sites.createSite(
        const DiveSite(
          id: 's1',
          diverId: 'a',
          name: 'Octopus Hole',
          location: GeoPoint(47.61, -122.31),
          shoreBearingDeg: 275,
        ),
      );
      final before = (await builder().build(diverId: 'a')).hash;
      expect((await builder().build(diverId: 'a')).hash, before);

      final site = (await sites.getSiteById('s1'))!;
      await sites.updateSite(site.copyWith(shoreBearingDeg: 90));

      expect((await builder().build(diverId: 'a')).hash, isNot(before));
    },
  );

  test('names in any script survive the trip', () async {
    await sites.createSite(
      const DiveSite(
        id: 's1',
        diverId: 'a',
        name: 'الثقب الأزرق 🐙',
        location: GeoPoint(28.57, 34.54),
      ),
    );

    final catalog = await builder().build(diverId: 'a');
    final decoded = jsonDecode(catalog.toJsonString()) as Map<String, Object?>;

    expect(
      ((decoded['sites']! as List).single as Map)['name'],
      'الثقب الأزرق 🐙',
    );
  });

  test('three thousand sites build in one list under a megabyte', () async {
    await db.batch((batch) {
      batch.insertAll(db.diveSites, [
        for (var i = 0; i < 3000; i++)
          DiveSitesCompanion.insert(
            id: 'site-$i',
            diverId: const Value('a'),
            name: 'Dive site number $i on the outer reef wall',
            latitude: Value(-10 + i * 0.01),
            longitude: Value(120 + i * 0.01),
            shoreBearingDeg: Value(i % 3 == 0 ? (i % 360).toDouble() : null),
            createdAt: created,
            updatedAt: created,
          ),
      ]);
    });

    final catalog = await builder().build(diverId: 'a');

    expect(catalog.sites, hasLength(3000));
    expect(utf8.encode(catalog.toJsonString()).length, lessThan(1024 * 1024));
  });
}
