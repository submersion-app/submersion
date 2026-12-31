import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';

import '../../../helpers/test_database.dart';

/// Issue #5286 adds three synced tables: a centre's prices and tag links
/// (parent-gated children of diveCenters) and a trip's cost lines (own
/// clock, last writer wins).
void main() {
  late AppDatabase db;
  late SyncDataSerializer serializer;

  setUp(() async {
    db = await setUpTestDatabase();
    serializer = SyncDataSerializer();
    await db.customStatement(
      "INSERT INTO divers (id, name, created_at, updated_at) "
      "VALUES ('d1', 'Diver', 0, 0)",
    );
    await db.customStatement(
      "INSERT INTO dive_centers (id, name, created_at, updated_at) "
      "VALUES ('c1', 'Blue Ocean', 0, 0)",
    );
    await db.customStatement(
      "INSERT INTO trips (id, name, start_date, end_date, created_at, "
      "updated_at) VALUES ('t1', 'Red Sea', 0, 0, 0, 0)",
    );
  });
  tearDown(tearDownTestDatabase);

  Map<String, dynamic> priceJson(String id) => {
    'id': id,
    'diveCenterId': 'c1',
    'kind': 'divePackage',
    'label': null,
    'diveCount': 10,
    'unit': 'each',
    'amount': 400.0,
    'currency': 'EUR',
    'notes': '',
    'sortOrder': 0,
    'createdAt': 1000,
    'updatedAt': 1000,
    'hlc': null,
  };

  Map<String, dynamic> costJson(String id, {int updatedAt = 1000}) => {
    'id': id,
    'tripId': 't1',
    'diverId': 'd1',
    'diveCenterId': 'c1',
    'sourcePriceId': null,
    'kind': 'divePackage',
    'description': '10-dive package',
    'quantity': 1.0,
    'unitAmount': 400.0,
    'currency': 'EUR',
    'status': 'paid',
    'paidOn': 5000,
    'notes': '',
    'sortOrder': 0,
    'createdAt': 1000,
    'updatedAt': updatedAt,
    'hlc': null,
  };

  test('the three entities are registered everywhere they must be', () {
    expect(SyncRepository.hlcTargets['diveCenterPrices'], (
      table: 'dive_center_prices',
      pk: 'id',
    ));
    expect(SyncRepository.hlcTargets['tripCosts'], (
      table: 'trip_costs',
      pk: 'id',
    ));
    expect(SyncRepository.hlcTargets['diveCenterTags'], (
      table: 'dive_center_tags',
      pk: 'id',
    ));
    expect(
      SyncDataSerializer.parentGatedChildEntities,
      containsAll(['diveCenterPrices', 'diveCenterTags']),
    );
    expect(
      SyncDataSerializer.parentGatedChildEntities,
      isNot(contains('tripCosts')),
    );
    expect(SyncService.entityHasUpdatedAt['diveCenterPrices'], isFalse);
    expect(SyncService.entityHasUpdatedAt['diveCenterTags'], isFalse);
    expect(SyncService.entityHasUpdatedAt['tripCosts'], isTrue);
    expect(
      SyncService.parentRefs['tripCosts']!.map(
        (r) => '${r.field}->${r.parent}:${r.nullable}',
      ),
      [
        'tripId->trips:false',
        'diverId->divers:false',
        'diveCenterId->diveCenters:true',
        'courseId->courses:true',
      ],
    );
    expect(
      SyncDataSerializer.debugBaseTableKeys,
      containsAll(['diveCenterPrices', 'tripCosts', 'diveCenterTags']),
    );
  });

  test('a price round-trips and deletes', () async {
    await serializer.upsertRecord('diveCenterPrices', priceJson('p1'));
    final row = await serializer.fetchRecord('diveCenterPrices', 'p1');
    expect(row!['amount'], 400.0);
    expect(row['diveCount'], 10);
    await serializer.upsertRecords('diveCenterPrices', [priceJson('p2')]);
    expect(
      (await serializer.fetchRecords('diveCenterPrices', ['p1', 'p2'])).keys,
      containsAll(['p1', 'p2']),
    );
    expect(
      await serializer.recordIdsFor('diveCenterPrices'),
      containsAll(['p1', 'p2']),
    );
    await serializer.deleteRecord('diveCenterPrices', 'p1');
    expect(await serializer.fetchRecord('diveCenterPrices', 'p1'), isNull);
  });

  test('a price whose centre moved is exported by watermark', () async {
    await serializer.upsertRecord('diveCenterPrices', priceJson('p1'));
    await SyncRepository().markRecordPending(
      entityType: 'diveCenters',
      recordId: 'c1',
      localUpdatedAt: 2000,
    );
    final since = await serializer.exportChangeset(
      deviceId: 'dev',
      hlcWatermark: '000000000000000:000000:0',
      deletions: const [],
    );
    expect(since.data.diveCenterPrices.map((r) => r['id']), contains('p1'));
  });

  test('a trip cost line round-trips, batches and deletes', () async {
    await serializer.upsertRecord('tripCosts', costJson('k1'));
    final row = await serializer.fetchRecord('tripCosts', 'k1');
    expect(row!['diverId'], 'd1');
    expect(row['status'], 'paid');
    expect(row['paidOn'], 5000);
    await serializer.upsertRecords('tripCosts', [costJson('k2')]);
    expect(
      await serializer.recordIdsFor('tripCosts'),
      containsAll(['k1', 'k2']),
    );
    await serializer.deleteRecord('tripCosts', 'k1');
    expect(await serializer.fetchRecord('tripCosts', 'k1'), isNull);
  });

  test('a pending trip cost line exports on its own clock', () async {
    await serializer.upsertRecord('tripCosts', costJson('k1'));
    await SyncRepository().markRecordPending(
      entityType: 'tripCosts',
      recordId: 'k1',
      localUpdatedAt: 2000,
    );
    final since = await serializer.exportChangeset(
      deviceId: 'dev',
      hlcWatermark: '000000000000000:000000:0',
      deletions: const [],
    );
    expect(since.data.tripCosts.map((r) => r['id']), contains('k1'));
  });

  group('centre tag links', () {
    Future<void> tag(String id, {required bool centers}) =>
        serializer.upsertRecord('tags', {
          'id': id,
          'diverId': null,
          'name': id,
          'color': null,
          'createdAt': 2,
          'updatedAt': 2,
          'hlc': null,
          'appliesToDives': true,
          'appliesToSites': false,
          'appliesToEquipment': false,
          'appliesToMedia': false,
          'appliesToDocuments': false,
          'appliesToCenters': centers,
        });

    Map<String, dynamic> link(String id, String tagId) => {
      'id': id,
      'diveCenterId': 'c1',
      'tagId': tagId,
      'createdAt': 3,
      'hlc': null,
    };

    test('a link to a centre tag applies and deletes', () async {
      await tag('avoid', centers: true);
      await serializer.upsertRecord('diveCenterTags', link('l1', 'avoid'));
      expect(await serializer.fetchRecord('diveCenterTags', 'l1'), isNotNull);
      await serializer.deleteRecord('diveCenterTags', 'l1');
      expect(await serializer.fetchRecord('diveCenterTags', 'l1'), isNull);
    });

    test('a link to a tag not offered on centres is refused', () async {
      await tag('dive-only', centers: false);
      await serializer.upsertRecord('diveCenterTags', link('l1', 'dive-only'));
      expect(await serializer.fetchRecord('diveCenterTags', 'l1'), isNull);
      await serializer.upsertRecords('diveCenterTags', [
        link('l2', 'dive-only'),
      ]);
      expect(await serializer.fetchRecord('diveCenterTags', 'l2'), isNull);
    });
  });
}
