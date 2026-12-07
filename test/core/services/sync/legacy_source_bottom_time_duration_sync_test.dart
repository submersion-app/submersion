import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/hlc.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_database.dart';

/// Issue #5325. The v419 repair moves no sync clock, so a sync store keeps a
/// source's old bottom-time duration, and a peer below v419 goes on
/// publishing it. A device past the rung never runs it again, so applying
/// such a row has to repair it.
void main() {
  late AppDatabase db;
  late SyncDataSerializer serializer;

  setUp(() async {
    SyncClock.instance.reset();
    db = await setUpTestDatabase();
    serializer = SyncDataSerializer();
  });

  tearDown(() async {
    SyncClock.instance.reset();
    await tearDownTestDatabase();
  });

  SyncService buildService() =>
      SyncService(syncRepository: SyncRepository(), serializer: serializer);

  SyncPayload payloadOf(SyncData data) => SyncPayload(
    version: syncFormatVersion,
    exportedAt: 9000,
    deviceId: 'peer-dev',
    checksum: sha256.convert(utf8.encode(jsonEncode(data.toJson()))).toString(),
    data: data,
    deletions: const {},
  );

  /// Later than anything the test has written locally, so the peer's row
  /// wins. Read when a payload is built: CI runs many files in one isolate.
  int peerUpdatedAt() => DateTime.now().millisecondsSinceEpoch + 60000;

  String peerHlc() => Hlc(
    DateTime.now().millisecondsSinceEpoch + 60000,
    0,
    'peer-dev',
  ).toString();

  final entry = DateTime.utc(2024, 5, 25, 13, 15, 33);

  /// A source that recorded 61 minutes, repaired here, and the same row as
  /// a peer below v419 publishes it: its duration the 1485 s bottom time.
  Future<SyncPayload> oldDurationPayload() async {
    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: 'dive', diveNumber: 1),
    );
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion.insert(
            id: 'source',
            diveId: 'dive',
            isPrimary: const Value(true),
            duration: const Value(3675),
            entryTime: Value(entry),
            exitTime: Value(entry.add(const Duration(seconds: 3675))),
            importedAt: DateTime.utc(2026, 5, 27),
            createdAt: DateTime.utc(2026, 5, 27),
          ),
        );
    final local = (await serializer.fetchRecord('diveDataSources', 'source'))!;
    return payloadOf(
      SyncData(
        diveDataSources: [
          {
            ...local,
            'duration': 1485,
            'updatedAt': peerUpdatedAt(),
            'hlc': peerHlc(),
          },
        ],
      ),
    );
  }

  Future<int?> durationNow() async => (await (db.select(
    db.diveDataSources,
  )..where((t) => t.id.equals('source'))).getSingle()).duration;

  test('an old duration applied from an older peer is repaired', () async {
    final result = await buildService().debugApplyPayload(
      await oldDurationPayload(),
    );

    expect(result.recordsApplied, greaterThan(0));
    expect(await durationNow(), 3675);
  });

  test('an old duration in an older base file is repaired', () async {
    final payload = await oldDurationPayload();
    final dir = await Directory.systemTemp.createTemp('legacy_duration');
    addTearDown(() => dir.delete(recursive: true));
    final file = File(p.join(dir.path, 'base.json'));
    await file.writeAsBytes(utf8.encode(jsonEncode(payload.toJson())));

    await buildService().debugApplyBaseFile(file.path);

    expect(await durationNow(), 3675);
  });
}
