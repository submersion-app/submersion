import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Value;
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

/// Issue #5582. The v436 rung removes a file's starting gas stored as a
/// switch, without a tombstone, so a peer below v436 goes on publishing
/// such rows, and a new device never ran the rung at all. Applying one has
/// to remove it.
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

  /// A single-gas dive held here, and the switch to its only cylinder at
  /// the first sample, as a peer below v436 imported and publishes it.
  Future<SyncPayload> legacyPeerPayload() async {
    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: 'dive', diveNumber: 1),
    );
    await db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion.insert(
            id: 'air',
            diveId: 'dive',
            tankRole: const Value('backGas'),
          ),
        );
    final updatedAt = DateTime.now().millisecondsSinceEpoch + 60000;
    final data = SyncData(
      gasSwitches: [
        {
          'id': 'start',
          'diveId': 'dive',
          'tankId': 'air',
          'timestamp': 10,
          'depth': null,
          'createdAt': updatedAt,
          'computerId': null,
          'hlc': Hlc(updatedAt, 0, 'peer-dev').toString(),
        },
      ],
    );
    return SyncPayload(
      version: syncFormatVersion,
      exportedAt: 9000,
      deviceId: 'peer-dev',
      checksum: sha256
          .convert(utf8.encode(jsonEncode(data.toJson())))
          .toString(),
      data: data,
      deletions: const {},
    );
  }

  Future<List<GasSwitche>> switches() => db.select(db.gasSwitches).get();

  test('a switch arriving alone from an older peer is removed', () async {
    final payload = await legacyPeerPayload();

    await buildService().debugApplyPayload(payload);

    expect(await switches(), isEmpty);
  });

  test('a base file from an older peer is repaired', () async {
    final payload = await legacyPeerPayload();
    final dir = await Directory.systemTemp.createTemp('legacy_start_switch');
    addTearDown(() => dir.delete(recursive: true));
    final file = File(p.join(dir.path, 'base.json'));
    await file.writeAsBytes(utf8.encode(jsonEncode(payload.toJson())));

    await buildService().debugApplyBaseFile(file.path);

    expect(await switches(), isEmpty);
  });

  test('a dive whose switches the diver edited keeps them', () async {
    final payload = await legacyPeerPayload();
    await db.customStatement(
      "UPDATE dives SET gas_switches_edited = 1 WHERE id = 'dive'",
    );

    await buildService().debugApplyPayload(payload);

    expect((await switches()).map((s) => s.id), ['start']);
  });
}
