import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/trip_cost_dive_identity.dart';
import 'package:submersion/core/services/sync/hlc.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';

import '../../../helpers/changeset_test_helpers.dart';
import '../../../helpers/fake_cloud_storage_provider.dart';
import '../../../helpers/test_database.dart';

/// Which dives used a trip cost line (v466, issue #5959): a clocked child of
/// the line that travels without its line or its dive, and one row per dive
/// so two devices settle on one line.
void main() {
  late AppDatabase db;
  late SyncDataSerializer serializer;
  late FakeCloudStorageProvider cloud;
  final linkId = tripCostDiveId('dive-1');

  setUp(() async {
    db = await setUpTestDatabase();
    serializer = SyncDataSerializer();
    cloud = FakeCloudStorageProvider();
    for (final sql in [
      "INSERT INTO divers (id, name, created_at, updated_at) "
          "VALUES ('d1', 'Diver', 0, 0)",
      "INSERT INTO trips (id, name, start_date, end_date, created_at, "
          "updated_at) VALUES ('t1', 'Red Sea', 0, 0, 0, 0)",
      "INSERT INTO courses (id, diver_id, name, agency, start_date, "
          "created_at, updated_at) VALUES ('co1', 'd1', 'AOW', 'padi', 0, 0, 0)",
      "INSERT INTO dives (id, diver_id, trip_id, dive_date_time, created_at, "
          "updated_at) VALUES ('dive-1', 'd1', 't1', 0, 0, 0)",
      for (final id in ['a', 'b'])
        "INSERT INTO trip_costs (id, trip_id, diver_id, kind, quantity, "
            "unit_amount, status, dives_each, course_id, created_at, "
            "updated_at) VALUES ('$id', 't1', 'd1', 'divePackage', 4, 121.8, "
            "'paid', 2, 'co1', 0, 0)",
      "INSERT INTO trip_cost_dives (id, trip_cost_id, dive_id, created_at) "
          "VALUES ('$linkId', 'a', 'dive-1', 0)",
    ]) {
      await db.customStatement(sql);
    }
  });
  tearDown(tearDownTestDatabase);

  Future<void> pull(SyncData data) async {
    await seedPeerBaseFromPayload(
      cloud,
      'peer-b',
      SyncPayload(
        version: syncFormatVersion,
        exportedAt: 9000,
        deviceId: 'peer-b',
        checksum: sha256
            .convert(utf8.encode(jsonEncode(data.toJson())))
            .toString(),
        data: data,
        deletions: const {},
      ),
    );
    final result = await SyncService(
      syncRepository: SyncRepository(),
      serializer: serializer,
      cloudProvider: cloud,
    ).performSync();
    expect(result.status, isNot(SyncResultStatus.error));
  }

  /// Stamps the row here and hands back its JSON, as already published.
  Future<Map<String, dynamic>> published(String type, String id) async {
    await SyncRepository().markRecordPending(
      entityType: type,
      recordId: id,
      localUpdatedAt: 1,
    );
    final row = (await serializer.fetchRecord(type, id))!;
    await SyncRepository().clearAllSyncRecords();
    return row;
  }

  String shifted(Map<String, dynamic> row, int ms) {
    final hlc = Hlc.parse(row['hlc'] as String);
    return Hlc(hlc.physicalTime + ms, hlc.counter, 'peer-b').toString();
  }

  test('the id comes from the dive alone', () {
    expect(tripCostDiveId('a'), tripCostDiveId('a'));
    expect(tripCostDiveId('a'), isNot(tripCostDiveId('b')));
    // Frozen: a changed name string would fork every link in a synced fleet.
    expect(linkId, '5bc84e29-b7ab-54e1-9c29-f15e79f56d6b');
  });

  test('a link round-trips and deletes', () async {
    final row = (await serializer.fetchRecord('tripCostDives', linkId))!;
    expect(row['tripCostId'], 'a');
    expect(row['diveId'], 'dive-1');
    await serializer.deleteRecord('tripCostDives', linkId);
    expect(await serializer.fetchRecord('tripCostDives', linkId), isNull);
    await serializer.upsertRecords('tripCostDives', [row]);
    expect(await serializer.recordIdsFor('tripCostDives'), {linkId});
  });

  test('a pending link exports without its line or its dive', () async {
    await SyncRepository().markRecordPending(
      entityType: 'tripCostDives',
      recordId: linkId,
      localUpdatedAt: 1,
    );
    final since = await serializer.exportChangeset(
      deviceId: 'dev',
      hlcWatermark: const Hlc(1, 0, 'dev').toString(),
      deletions: const [],
    );
    expect(since.data.tripCostDives.map((r) => r['id']), [linkId]);
    expect(since.data.tripCosts, isEmpty);
    expect(since.data.dives, isEmpty);
  });

  test('a changed line exports with its dives', () async {
    await SyncRepository().markRecordPending(
      entityType: 'tripCosts',
      recordId: 'a',
      localUpdatedAt: 1,
    );
    final since = await serializer.exportChangeset(
      deviceId: 'dev',
      hlcWatermark: const Hlc(1, 0, 'dev').toString(),
      deletions: const [],
    );
    expect(since.data.tripCosts.map((r) => r['id']), ['a']);
    expect(since.data.tripCostDives.map((r) => r['id']), [linkId]);
  });

  test("a peer's older link does not move the dive back", () async {
    final local = await published('tripCostDives', linkId);
    await pull(
      SyncData(
        tripCostDives: [
          {...local, 'tripCostId': 'b', 'hlc': shifted(local, -1000)},
        ],
      ),
    );
    expect(
      (await serializer.fetchRecord('tripCostDives', linkId))!['tripCostId'],
      'a',
    );
  });

  test('a newer copy moves the dive to the other line', () async {
    final local = await published('tripCostDives', linkId);
    await pull(
      SyncData(
        tripCostDives: [
          {...local, 'tripCostId': 'b', 'hlc': shifted(local, 1000)},
        ],
      ),
    );
    final rows = await db.select(db.tripCostDives).get();
    expect(rows.single.tripCostId, 'b');
  });

  test('a peer too old to send the count and the course keeps them', () async {
    final local = await published('tripCosts', 'a');
    final older = {...local, 'updatedAt': 5, 'hlc': shifted(local, 1000)}
      ..remove('divesEach')
      ..remove('courseId');
    await pull(SyncData(tripCosts: [older]));
    final row = (await serializer.fetchRecord('tripCosts', 'a'))!;
    expect(row['updatedAt'], 5);
    expect(row['divesEach'], 2);
    expect(row['courseId'], 'co1');
  });

  test('clearing the count and the course on one device clears them '
      'here', () async {
    final local = await published('tripCosts', 'a');
    await pull(
      SyncData(
        tripCosts: [
          {
            ...local,
            'divesEach': null,
            'courseId': null,
            'updatedAt': 9,
            'hlc': shifted(local, 2000),
          },
        ],
      ),
    );
    final row = (await serializer.fetchRecord('tripCosts', 'a'))!;
    expect(row['divesEach'], isNull);
    expect(row['courseId'], isNull);
  });
}
