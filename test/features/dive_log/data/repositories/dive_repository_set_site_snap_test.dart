import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';

import '../../../../helpers/test_database.dart';

/// A site linked through [DiveRepository.setSite] (the site suggestion banner
/// and the Match Sites review) snaps the same values the dive form's site
/// picker does: water type, entry/exit methods and dive types (issue #3196).
void main() {
  late AppDatabase db;
  late DiveRepository repo;

  setUp(() async {
    db = await setUpTestDatabase();
    repo = DiveRepository();
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  Future<void> insertDive(
    String id, {
    String? waterType,
    String? entryMethod,
    String? exitMethod,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: Value(id),
            diveDateTime: Value(now),
            waterType: Value(waterType),
            entryMethod: Value(entryMethod),
            exitMethod: Value(exitMethod),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
  }

  Future<void> insertSite(
    String id, {
    String? waterType,
    String? entryMethod,
    String? exitMethod,
    List<String> siteTypeIds = const [],
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.diveSites)
        .insert(
          DiveSitesCompanion(
            id: Value(id),
            name: Value('Site $id'),
            waterType: Value(waterType),
            entryMethod: Value(entryMethod),
            exitMethod: Value(exitMethod),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
    for (final typeId in siteTypeIds) {
      await db
          .into(db.siteSiteTypes)
          .insert(
            SiteSiteTypesCompanion(
              id: Value('$id-$typeId'),
              siteId: Value(id),
              siteTypeId: Value(typeId),
              createdAt: Value(now),
            ),
          );
    }
  }

  // Issue #5967: a download links sites on its own, from what it read of the
  // dive a moment before.
  group('setSiteIfUnchanged', () {
    Future<String?> siteOf(String id) async => (await (db.select(
      db.dives,
    )..where((t) => t.id.equals(id))).getSingle()).siteId;

    Future<int> pendingDives() async => (await (db.select(
      db.syncRecords,
    )..where((t) => t.entityType.equals('dives'))).get()).length;

    setUp(() async {
      await insertDive('d1', waterType: 'fresh');
      await insertSite('s1', waterType: 'salt');
      await insertSite('s2', waterType: 'brackish');
    });

    test('links a dive still without a site, as setSite does', () async {
      expect(
        await repo.setSiteIfUnchanged('d1', 's1', expectedSiteId: null),
        isTrue,
      );
      final dive = (await repo.getDiveById('d1'))!;
      expect(dive.site?.id, 's1');
      expect(dive.effectiveWaterType, WaterType.salt);
      expect(await pendingDives(), 1);
    });

    test('leaves a dive given a site since, and marks nothing', () async {
      await db.customStatement("UPDATE dives SET site_id = 's2'");

      expect(
        await repo.setSiteIfUnchanged('d1', 's1', expectedSiteId: null),
        isFalse,
      );
      expect(await siteOf('d1'), 's2');
      expect(await pendingDives(), 0);
    });

    test('unlinks only from the site it was told', () async {
      await repo.setSite('d1', 's2');
      expect(
        await repo.setSiteIfUnchanged('d1', null, expectedSiteId: 's1'),
        isFalse,
      );
      expect(await siteOf('d1'), 's2');

      expect(
        await repo.setSiteIfUnchanged('d1', null, expectedSiteId: 's2'),
        isTrue,
      );
      expect(await siteOf('d1'), isNull);
    });

    test('says so when the dive is gone', () async {
      expect(
        await repo.setSiteIfUnchanged('gone', 's1', expectedSiteId: null),
        isFalse,
      );
    });
  });

  // Issue #5040: a site's water type is read through, not copied.
  group('water type', () {
    test('reads the site water type without copying it', () async {
      await insertDive('d1');
      await insertSite('s1', waterType: 'salt');

      await repo.setSite('d1', 's1');

      final dive = (await repo.getDiveById('d1'))!;
      expect(dive.waterType, isNull);
      expect(dive.effectiveWaterType, WaterType.salt);
    });

    test('gives way to the new site value', () async {
      await insertDive('d1', waterType: 'fresh');
      await insertSite('s1', waterType: 'brackish');

      await repo.setSite('d1', 's1');

      final dive = (await repo.getDiveById('d1'))!;
      expect(dive.waterType, isNull);
      expect(dive.effectiveWaterType, WaterType.brackish);
    });

    test('keeps the dive value when the site has none', () async {
      await insertDive('d1', waterType: 'fresh');
      await insertSite('s1');

      await repo.setSite('d1', 's1');

      expect((await repo.getDiveById('d1'))!.waterType, WaterType.fresh);
    });

    test('never rewrites a stored value it does not recognise', () async {
      await insertDive('d1', waterType: 'lake');
      await insertSite('s1');

      await repo.setSite('d1', 's1');

      final row = await (db.select(
        db.dives,
      )..where((t) => t.id.equals('d1'))).getSingle();
      expect(row.waterType, 'lake');
      expect(row.siteId, 's1');
    });

    test('keeps the dive value when the site is cleared', () async {
      await insertDive('d1', waterType: 'fresh');
      await insertSite('s1');
      await repo.setSite('d1', 's1');

      await repo.setSite('d1', null);

      final dive = (await repo.getDiveById('d1'))!;
      expect(dive.site, isNull);
      expect(dive.waterType, WaterType.fresh);
    });

    test("clearing the site takes the site's water type with it", () async {
      await insertDive('d1');
      await insertSite('s1', waterType: 'salt');
      await repo.setSite('d1', 's1');

      await repo.setSite('d1', null);

      expect((await repo.getDiveById('d1'))!.effectiveWaterType, isNull);
    });
  });

  group('entry and exit methods', () {
    test('a linked exit follows the site entry method', () async {
      await insertDive('d1');
      await insertSite('s1', entryMethod: 'shore');

      await repo.setSite('d1', 's1');

      final dive = (await repo.getDiveById('d1'))!;
      expect(dive.entryMethod, EntryMethod.shore);
      expect(dive.exitMethod, EntryMethod.shore);
    });

    test('an explicit site exit method applies', () async {
      await insertDive('d1');
      await insertSite('s1', entryMethod: 'boat', exitMethod: 'shore');

      await repo.setSite('d1', 's1');

      final dive = (await repo.getDiveById('d1'))!;
      expect(dive.entryMethod, EntryMethod.boat);
      expect(dive.exitMethod, EntryMethod.shore);
    });

    test('a manual exit override survives', () async {
      await insertDive('d1', entryMethod: 'boat', exitMethod: 'shore');
      await insertSite('s1', entryMethod: 'giantStride', exitMethod: 'boat');

      await repo.setSite('d1', 's1');

      final dive = (await repo.getDiveById('d1'))!;
      expect(dive.entryMethod, EntryMethod.giantStride);
      expect(dive.exitMethod, EntryMethod.shore);
    });
  });

  test('an unrecognised manual exit is never taken for a linked one', () async {
    await insertDive('d1', entryMethod: 'boat', exitMethod: 'zipline');
    await insertSite('s1', entryMethod: 'shore');

    await repo.setSite('d1', 's1');

    final row = await (db.select(
      db.dives,
    )..where((t) => t.id.equals('d1'))).getSingle();
    expect(row.entryMethod, 'shore');
    expect(row.exitMethod, 'zipline');
  });

  test('the analysis dive carries its site, for the water fallback', () async {
    await insertDive('d1');
    await insertSite('s1', waterType: 'fresh');
    await repo.setSite('d1', 's1');
    await db.customStatement(
      "UPDATE dives SET water_type = NULL WHERE id = 'd1'",
    );

    final dive = (await repo.getDiveForAnalysis('d1'))!;

    expect(dive.effectiveWaterType, WaterType.fresh);
  });

  test('a missing dive is left alone', () async {
    await insertSite('s1', waterType: 'salt');

    await repo.setSite('nope', 's1');

    expect(await repo.getDiveById('nope'), isNull);
  });

  group('watchSiteAnalysisValueChanges', () {
    /// The tick is debounced (300 ms), so each wait outlasts it. The
    /// subscription is cancelled here, while the database is still open.
    Future<int> ticksDuring(Future<void> Function() writes) async {
      const settle = Duration(milliseconds: 500);
      var ticks = 0;
      final sub = repo
          .watchSiteAnalysisValueChanges('d1')
          .listen((_) => ticks++);
      await Future<void>.delayed(settle);
      await writes();
      await Future<void>.delayed(settle);
      await sub.cancel();
      return ticks;
    }

    test('ticks when the dive site water type changes', () async {
      await insertDive('d1');
      await insertSite('s1', waterType: 'salt');
      await repo.setSite('d1', 's1');

      final ticks = await ticksDuring(
        () => (db.update(db.diveSites)..where((t) => t.id.equals('s1'))).write(
          const DiveSitesCompanion(waterType: Value('fresh')),
        ),
      );

      expect(ticks, 1);
    });

    test('ticks when the dive site altitude changes', () async {
      // The dive reads its site's altitude through (issue #5040), so an
      // altitude edit changes its deco environment as a water type edit does.
      await insertDive('d1');
      await insertSite('s1', waterType: 'fresh');
      await repo.setSite('d1', 's1');

      final ticks = await ticksDuring(
        () => (db.update(db.diveSites)..where((t) => t.id.equals('s1'))).write(
          const DiveSitesCompanion(altitude: Value(1200)),
        ),
      );

      expect(ticks, 1);
    });

    test('stays quiet for other site writes', () async {
      await insertDive('d1');
      await insertSite('s1', waterType: 'salt');
      await insertSite('other', waterType: 'salt');
      await repo.setSite('d1', 's1');

      final ticks = await ticksDuring(() async {
        await (db.update(db.diveSites)..where((t) => t.id.equals('s1'))).write(
          const DiveSitesCompanion(notes: Value('calm')),
        );
        await (db.update(db.diveSites)..where((t) => t.id.equals('other')))
            .write(const DiveSitesCompanion(waterType: Value('fresh')));
      });

      expect(ticks, 0);
    });
  });

  group('dive types', () {
    test('adds the dive types the site types stand for', () async {
      await insertDive('d1');
      await insertSite('s1', siteTypeIds: ['wreck']);

      await repo.setSite('d1', 's1');

      final dive = (await repo.getDiveById('d1'))!;
      expect(dive.diveTypeIds, containsAll(['recreational', 'wreck']));
    });

    test('leaves the dive types alone for a site without types', () async {
      await insertDive('d1');
      await insertSite('s1', waterType: 'salt');

      await repo.setSite('d1', 's1');

      expect((await repo.getDiveById('d1'))!.diveTypeIds, ['recreational']);
    });
  });
}
