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
            startDate: const Value(0),
            endDate: const Value(0),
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

  test('a wish does not give way when what it stood for cannot be '
      'kept', () async {
    await db.customStatement(
      'CREATE TRIGGER full_disk BEFORE INSERT ON settings '
      "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
    );
    await expectLater(
      serializer.upsertRecord('tripSiteWishes', {
        'id': 'a-wish',
        'tripId': 'trip-1',
        'siteId': 'site-1',
        'createdAt': 2,
        'updatedAt': 2,
      }),
      throwsA(anything),
    );

    final held = await db.select(db.tripSiteWishes).get();
    expect([for (final wish in held) wish.id], ['wish-1']);
  });

  group('two devices that wish for the same site', () {
    Future<List<String>> wishIds() async => [
      for (final r in await db.select(db.tripSiteWishes).get()) r.id,
    ];

    Map<String, dynamic> peerCopy(String id, {int? checkedOffAt}) => {
      'id': id,
      'tripId': 'trip-1',
      'siteId': 'site-1',
      'checkedOffAt': checkedOffAt,
      'createdAt': 2,
      'updatedAt': 2,
      'hlc': null,
    };

    test('settle on the peer copy when its id is lower', () async {
      await serializer.upsertRecord(
        'tripSiteWishes',
        peerCopy('wish-0', checkedOffAt: 7),
      );
      expect(await wishIds(), ['wish-0']);
      final kept = await serializer.fetchRecord('tripSiteWishes', 'wish-0');
      expect(kept!['checkedOffAt'], 7);
    });

    test('keep the local copy when its id is lower', () async {
      await serializer.upsertRecord('tripSiteWishes', peerCopy('wish-9'));
      expect(await wishIds(), ['wish-1']);
    });

    test('settle on the lowest id within one batch too', () async {
      await serializer.upsertRecords('tripSiteWishes', [
        peerCopy('wish-5'),
        peerCopy('wish-0', checkedOffAt: 7),
      ]);
      expect(await wishIds(), ['wish-0']);
    });

    Future<void> stampLocal({int? checkedOffAt, String? hlc}) async {
      await (db.update(
        db.tripSiteWishes,
      )..where((t) => t.id.equals('wish-1'))).write(
        TripSiteWishesCompanion(
          checkedOffAt: Value(checkedOffAt),
          hlc: Value(hlc),
        ),
      );
    }

    const older = '2026-12-01T00:00:00.000-0000';
    const newer = '2026-12-02T00:00:00.000-0000';

    test('keep a newer tick from the copy that gives way', () async {
      // Marking stamps the row's own clock, so the stamp comes after it.
      await SyncRepository().markRecordPending(
        entityType: 'tripSiteWishes',
        recordId: 'wish-1',
        localUpdatedAt: 1,
      );
      await stampLocal(checkedOffAt: 4, hlc: newer);
      await serializer.upsertRecord('tripSiteWishes', {
        ...peerCopy('wish-0'),
        'hlc': older,
      });
      expect(await wishIds(), ['wish-0']);
      final kept = await serializer.fetchRecord('tripSiteWishes', 'wish-0');
      expect(kept!['checkedOffAt'], 4);
      // The tick made here still goes out, under the id that survived.
      final marks = await db
          .customSelect(
            'SELECT record_id FROM sync_records '
            "WHERE entity_type = 'tripSiteWishes'",
          )
          .get();
      expect(marks.map((r) => r.read<String>('record_id')), ['wish-0']);
    });

    test('take a newer tick from the copy that is skipped', () async {
      await stampLocal(hlc: older);
      await serializer.upsertRecord('tripSiteWishes', {
        ...peerCopy('wish-9', checkedOffAt: 7),
        'hlc': newer,
      });
      expect(await wishIds(), ['wish-1']);
      final kept = await serializer.fetchRecord('tripSiteWishes', 'wish-1');
      expect(kept!['checkedOffAt'], 7);
    });

    test('take the newest tick within one batch', () async {
      await stampLocal(hlc: older);
      await serializer.upsertRecords('tripSiteWishes', [
        {...peerCopy('wish-0'), 'hlc': older},
        {...peerCopy('wish-5', checkedOffAt: 8), 'hlc': newer},
      ]);
      expect(await wishIds(), ['wish-0']);
      final kept = await serializer.fetchRecord('tripSiteWishes', 'wish-0');
      expect(kept!['checkedOffAt'], 8);
    });

    test('still update a copy arriving again under its own id', () async {
      await serializer.upsertRecords('tripSiteWishes', [
        {...peerCopy('wish-1'), 'checkedOffAt': 9, 'updatedAt': 3},
      ]);
      final row = await serializer.fetchRecord('tripSiteWishes', 'wish-1');
      expect(row!['checkedOffAt'], 9);
    });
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
