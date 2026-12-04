// Issue #5240, through the real merge path. v411 added
// dive_plans.summary_printed_runtime_minutes, the runtime a plan's own table
// prints. The floor holds readers below 411, but it is one-directional: an
// older peer's plan payloads still arrive here, WITHOUT the key, and the
// #474 overlay refills omitted keys from the local row. A peer that changed
// the plan's runtime must not leave this device listing the old figure.
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart' show AppDatabase;
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/hlc.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/features/planner/data/repositories/dive_plan_repository.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart';

import '../../../helpers/changeset_test_helpers.dart';
import '../../../helpers/fake_cloud_storage_provider.dart';
import '../../../helpers/test_database.dart';

void main() {
  late FakeCloudStorageProvider cloud;

  setUp(() async {
    await setUpTestDatabase();
    cloud = FakeCloudStorageProvider();
  });

  tearDown(() => DatabaseService.instance.resetForTesting());

  test('the floor holds readers that cannot carry the printed runtime', () {
    expect(
      AppDatabase.minimumCompatibleSchemaVersion,
      greaterThanOrEqualTo(411),
    );
  });

  /// A saved plan whose table prints 12 minutes for its 11′06″, returned as
  /// the full exported row.
  Future<Map<String, dynamic>> seedPlan() async {
    final now = DateTime(2026, 11, 30);
    await DivePlanRepository().savePlan(
      DivePlan(id: 'p1', name: 'Reef', createdAt: now, updatedAt: now),
      summary: const PlanSummaryData(
        maxDepth: 10,
        runtimeSeconds: 666,
        printedRuntimeMinutes: 12,
      ),
    );
    final row = await SyncDataSerializer().fetchRecord('divePlans', 'p1');
    expect(row!['summaryPrintedRuntimeMinutes'], 12, reason: 'precondition');
    expect(row['hlc'], isNotNull, reason: 'precondition: row is clocked');
    await SyncRepository().resetSyncState();
    return Map<String, dynamic>.from(row);
  }

  /// [row] as a pre-v411 peer republishes it, edited by [edit], with a
  /// strictly newer clock so it wins last-writer-wins.
  Future<Map<String, dynamic>> pullPeerEdit(
    Map<String, dynamic> row,
    void Function(Map<String, dynamic>) edit,
  ) async {
    final peerRow = Map<String, dynamic>.from(row)
      ..remove('summaryPrintedRuntimeMinutes');
    edit(peerRow);
    peerRow['hlc'] = Hlc(
      Hlc.parse(row['hlc'] as String).physicalTime + 60000,
      0,
      'peer-409',
    ).toString();
    peerRow['updatedAt'] = (row['updatedAt'] as int) + 60000;

    final data = SyncData(divePlans: [peerRow]);
    final payload = SyncPayload(
      version: syncFormatVersion,
      exportedAt: 9000,
      deviceId: 'peer-409',
      checksum: sha256
          .convert(utf8.encode(jsonEncode(data.toJson())))
          .toString(),
      data: data,
      deletions: const {},
    );
    await seedPeerBaseFromPayload(cloud, 'peer-409', payload);
    final result = await SyncService(
      syncRepository: SyncRepository(),
      serializer: SyncDataSerializer(),
      cloudProvider: cloud,
    ).performSync();
    expect(result.status, isNot(SyncResultStatus.error));
    return (await SyncDataSerializer().fetchRecord('divePlans', 'p1'))!;
  }

  test('an old peer that changes the runtime clears the printed one', () async {
    final row = await seedPlan();

    final after = await pullPeerEdit(
      row,
      (r) => r['summaryRuntimeSeconds'] = 3600,
    );

    expect(after['summaryRuntimeSeconds'], 3600);
    expect(
      after['summaryPrintedRuntimeMinutes'],
      isNull,
      reason: 'keeping 12 would list the old plan for a 60 minute one',
    );
  });

  test('an old-peer rename keeps the printed runtime', () async {
    final row = await seedPlan();

    final after = await pullPeerEdit(row, (r) => r['name'] = 'Reef wall');

    expect(after['name'], 'Reef wall');
    expect(after['summaryPrintedRuntimeMinutes'], 12);
  });
}
