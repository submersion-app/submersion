import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';

import '../../../helpers/test_database.dart';

/// A trip's site wish list syncs as `tripSiteWishes`.
void main() {
  late AppDatabase db;
  late SyncDataSerializer serializer;

  setUp(() async {
    db = await setUpTestDatabase();
    serializer = SyncDataSerializer();
    await db
        .into(db.trips)
        .insert(
          TripsCompanion.insert(
            id: 'trip-1',
            name: 'Raja Ampat',
            startDate: 0,
            endDate: 0,
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    await db
        .into(db.diveSites)
        .insert(
          DiveSitesCompanion.insert(
            id: 'site-1',
            name: 'Cape Kri',
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    await db
        .into(db.tripSiteWishes)
        .insert(
          TripSiteWishesCompanion.insert(
            id: 'wish-1',
            tripId: 'trip-1',
            siteId: 'site-1',
            createdAt: 1,
            updatedAt: 1,
          ),
        );
  });

  tearDown(tearDownTestDatabase);

  test('export, fetch, upsert, and delete round-trip', () async {
    final record = await serializer.fetchRecord('tripSiteWishes', 'wish-1');
    expect(record, isNotNull);
    expect(record!['siteId'], 'site-1');
    expect(record['checkedOffAt'], isNull);

    // A remote tick merges over the local row.
    await serializer.upsertRecord('tripSiteWishes', {
      ...record,
      'checkedOffAt': 5,
      'updatedAt': 2,
    });
    final merged = await serializer.fetchRecord('tripSiteWishes', 'wish-1');
    expect(merged!['checkedOffAt'], 5);

    expect(await serializer.recordIdsFor('tripSiteWishes'), contains('wish-1'));

    await serializer.deleteRecord('tripSiteWishes', 'wish-1');
    expect(await serializer.fetchRecord('tripSiteWishes', 'wish-1'), isNull);
  });

  test('the delta export filters on the row own hlc', () async {
    await (db.update(
      db.tripSiteWishes,
    )..where((t) => t.id.equals('wish-1'))).write(
      const TripSiteWishesCompanion(hlc: Value('2026-12-01T00:00:00.000-0000')),
    );

    Future<int> changesetCount(String? watermark) async {
      final payload = await serializer.exportChangeset(
        deviceId: 'device-1',
        hlcWatermark: watermark,
        deletions: const [],
      );
      return payload.data.tripSiteWishes.length;
    }

    expect(await changesetCount(null), 1);
    expect(await changesetCount('2026-12-02T00:00:00.000-0000'), 0);
    expect(await changesetCount('2026-11-30T00:00:00.000-0000'), 1);
  });

  test('the payload carries the list under its key', () {
    final data = SyncData.fromJson({
      'tripSiteWishes': [
        {'id': 'wish-2'},
      ],
    });
    expect(data.tripSiteWishes.single['id'], 'wish-2');
    expect(data.toJson()['tripSiteWishes'], hasLength(1));
  });

  test('is registered as an hlc target with an updatedAt flag', () {
    expect(
      SyncRepository.hlcTargets['tripSiteWishes']!.table,
      'trip_site_wishes',
    );
    expect(SyncService.entityHasUpdatedAt['tripSiteWishes'], isTrue);
  });
}
