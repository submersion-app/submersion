import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/domain/visibility/visibility_scale.dart';
import 'package:submersion/core/domain/visibility/visibility_scales.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/bulk_dive_edit_service.dart';
import 'package:submersion/features/dive_log/domain/entities/bulk_edit_request.dart';
import 'package:submersion/features/marine_life/data/repositories/species_repository.dart';

import '../../../../helpers/test_database.dart';

/// A band picked in bulk edit lands on each dive as that band's range on the
/// dive's own scale (issue #5212): Good on a lake dive and on a sea dive
/// saves each one's Good range. The water type read is the one the dive has
/// once this edit is written, so a site or water type set in the same edit
/// counts.
void main() {
  late AppDatabase db;
  late BulkDiveEditService service;

  // Salt is tropical (Good 15-30 m), fresh is cold water (Good 6-12 m).
  const scales = VisibilityScales(
    salt: VisibilityScale.tropical,
    fresh: VisibilityScale.coldWater,
    brackish: VisibilityScale.temperate,
  );
  const good = VisibilityBandPick(band: VisibilityBand.good, scales: scales);

  setUp(() async {
    db = await setUpTestDatabase();
    service = BulkDiveEditService(
      DiveRepository(),
      BuddyRepository(),
      SpeciesRepository(),
    );
  });
  tearDown(() async => tearDownTestDatabase());

  Future<void> insertDive(
    String id, {
    String? waterType,
    String? siteId,
    double? visibilityMeters,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: Value(id),
            diveDateTime: Value(now),
            waterType: Value(waterType),
            siteId: Value(siteId),
            visibilityMeters: Value(visibilityMeters),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
  }

  Future<void> insertSite(String id, String waterType) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.diveSites)
        .insert(
          DiveSitesCompanion(
            id: Value(id),
            name: Value('Site $id'),
            waterType: Value(waterType),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
  }

  Future<(double?, double?, double?)> visibilityOf(String id) async {
    final r = await (db.select(
      db.dives,
    )..where((t) => t.id.equals(id))).getSingle();
    return (r.visibilityMeters, r.visibilityMinMeters, r.visibilityMaxMeters);
  }

  test('each dive gets Good on its own water type scale', () async {
    await insertDive('lake', waterType: 'fresh', visibilityMeters: 3);
    await insertDive('sea', waterType: 'salt');
    await insertSite('quarry', 'fresh');
    await insertDive('quarry-dive', siteId: 'quarry');
    await insertDive('unknown');

    await service.apply(
      const BulkEditRequest(
        diveIds: ['lake', 'sea', 'quarry-dive', 'unknown'],
        visibilityBand: good,
      ),
    );

    // A measured distance gives way to the picked range.
    expect(await visibilityOf('lake'), (null, 6.0, 12.0));
    expect(await visibilityOf('sea'), (null, 15.0, 30.0));
    expect(await visibilityOf('quarry-dive'), (null, 6.0, 12.0));
    expect(await visibilityOf('unknown'), (null, 15.0, 30.0));
  });

  test('a site set in the same edit decides the scale', () async {
    await insertDive('d1');
    await insertSite('lake', 'fresh');

    await service.apply(
      const BulkEditRequest(
        diveIds: ['d1'],
        ops: [SiteOp(siteId: 'lake')],
        visibilityBand: good,
      ),
    );

    expect(await visibilityOf('d1'), (null, 6.0, 12.0));
  });

  test('a water type set in the same edit decides the scale', () async {
    await insertDive('d1', waterType: 'salt');

    await service.apply(
      const BulkEditRequest(
        diveIds: ['d1'],
        scalars: DivesCompanion(waterType: Value('fresh')),
        visibilityBand: good,
      ),
    );

    expect(await visibilityOf('d1'), (null, 6.0, 12.0));
  });

  test('undo restores every dive as it was', () async {
    await insertDive('lake', waterType: 'fresh', visibilityMeters: 3);
    await insertDive('sea', waterType: 'salt');

    final snapshot = await service.apply(
      const BulkEditRequest(diveIds: ['lake', 'sea'], visibilityBand: good),
    );
    await service.undo(snapshot);

    expect(await visibilityOf('lake'), (3.0, null, null));
    expect(await visibilityOf('sea'), (null, null, null));
  });

  group('a trip scale (issue #5543)', () {
    Future<void> insertTrip(String id, {String? scale, String? parent}) =>
        db.customStatement(
          'INSERT INTO trips (id, name, start_date, end_date, parent_trip_id, '
          'visibility_scale, created_at, updated_at) '
          'VALUES (?, ?, 0, 0, ?, ?, 0, 0)',
          [id, id, parent, scale],
        );

    Future<void> onTrip(String diveId, String tripId) => db.customStatement(
      'UPDATE dives SET trip_id = ? WHERE id = ?',
      [tripId, diveId],
    );

    test('a dive on a Cold water trip gets that Good', () async {
      await insertTrip('home', scale: 'coldWater');
      await insertDive('reef', waterType: 'salt');
      await insertDive('away', waterType: 'salt');
      await onTrip('reef', 'home');

      await service.apply(
        const BulkEditRequest(diveIds: ['reef', 'away'], visibilityBand: good),
      );

      expect(await visibilityOf('reef'), (null, 6.0, 12.0));
      expect(await visibilityOf('away'), (null, 15.0, 30.0));
    });

    test('a side trip with none takes its parent', () async {
      await insertTrip('home', scale: 'coldWater');
      await insertTrip('weekend', parent: 'home');
      await insertDive('d1', waterType: 'salt');
      await onTrip('d1', 'weekend');

      await service.apply(
        const BulkEditRequest(diveIds: ['d1'], visibilityBand: good),
      );

      expect(await visibilityOf('d1'), (null, 6.0, 12.0));
    });

    test('a trip set in the same edit decides the scale', () async {
      await insertTrip('home', scale: 'coldWater');
      await insertDive('d1', waterType: 'salt');

      await service.apply(
        const BulkEditRequest(
          diveIds: ['d1'],
          scalars: DivesCompanion(tripId: Value('home')),
          visibilityBand: good,
        ),
      );

      expect(await visibilityOf('d1'), (null, 6.0, 12.0));
    });
  });
}
