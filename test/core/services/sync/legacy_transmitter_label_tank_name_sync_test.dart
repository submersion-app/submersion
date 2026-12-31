import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/transmitter_label_tank_name_repair.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/sync/hlc.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/features/change_log/data/repositories/change_log_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_database.dart';

/// Issue #5353. The v430 clear moves no sync clock, so a sync store keeps a
/// cylinder named after its transmitter's label, and a peer below v430 goes
/// on filing labels as names. A device past the rung never runs it again,
/// so applying such a row has to clear it, even when the cylinder arrives
/// without its dive.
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

  /// An unnamed cylinder fed by the diver's Swift GPS, and the same row as a
  /// peer below v430 publishes it: named after the transmitter.
  Future<SyncPayload> labelledTankPayload() async {
    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: 'dive', diveNumber: 1),
    );
    final diverId = (await (db.select(
      db.dives,
    )..where((t) => t.id.equals('dive'))).getSingle()).diverId;
    await db
        .into(db.transmitters)
        .insert(
          TransmittersCompanion.insert(
            id: 'swift',
            diverId: Value(diverId),
            transmitterSerial: const Value('173691'),
            label: 'Swift GPS',
            tankRole: 'backGas',
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    await db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion.insert(
            id: 'tank',
            diveId: 'dive',
            transmitterSerial: const Value('173691'),
          ),
        );
    final local = (await serializer.fetchRecord('diveTanks', 'tank'))!;
    return payloadOf(
      SyncData(
        diveTanks: [
          {
            ...local,
            'tankName': 'Swift GPS',
            'updatedAt': peerUpdatedAt(),
            'hlc': peerHlc(),
          },
        ],
      ),
    );
  }

  Future<String?> nameNow() async => (await (db.select(
    db.diveTanks,
  )..where((t) => t.id.equals('tank'))).getSingle()).tankName;

  test('a label filed as a name by an older peer is cleared', () async {
    final result = await buildService().debugApplyPayload(
      await labelledTankPayload(),
    );

    expect(result.recordsApplied, greaterThan(0));
    expect(await nameNow(), isNull);
  });

  test('a name a peer past the rung chose is kept, even one equal to the '
      'label: that build files no label', () async {
    final payload = await labelledTankPayload();

    await buildService().applyNearbyPayload(
      payload,
      lastSync: null,
      peerDeviceId: 'peer-dev',
      peerSchemaVersion: AppDatabase.currentSchemaVersion,
    );

    expect(await nameNow(), 'Swift GPS');
  });

  test('a name last written on this device is kept when a peer touches '
      'its dive', () async {
    SyncClock.instance.configure(nodeId: 'this-dev');
    await labelledTankPayload();
    await db.customStatement(
      "UPDATE dive_tanks SET tank_name = 'Swift GPS', "
      "hlc = '${const Hlc(1, 0, 'this-dev')}' WHERE id = 'tank'",
    );
    final dive = (await serializer.fetchRecord('dives', 'dive'))!;

    await buildService().debugApplyPayload(
      payloadOf(
        SyncData(
          dives: [
            {...dive, 'updatedAt': peerUpdatedAt(), 'hlc': peerHlc()},
          ],
        ),
      ),
    );

    expect(await nameNow(), 'Swift GPS');
  });

  test('a name the diver chose is kept when an older peer edits only the '
      'cylinder\'s pressure: the row carries that peer\'s clock, but the '
      'name did not change here', () async {
    await labelledTankPayload();
    // Chosen on a build past the rung, then synced to the older peer.
    await db.customStatement(
      "UPDATE dive_tanks SET tank_name = 'Swift GPS' WHERE id = 'tank'",
    );
    final local = (await serializer.fetchRecord('diveTanks', 'tank'))!;

    await buildService().debugApplyPayload(
      payloadOf(
        SyncData(
          diveTanks: [
            {
              ...local,
              'startPressure': 210.0,
              'updatedAt': peerUpdatedAt(),
              'hlc': peerHlc(),
            },
          ],
        ),
      ),
    );

    final row = await (db.select(
      db.diveTanks,
    )..where((t) => t.id.equals('tank'))).getSingle();
    expect(row.startPressure, 210.0);
    expect(row.tankName, 'Swift GPS');
  });

  test('a name the diver chose is kept when an older base file edits only '
      'the cylinder\'s pressure', () async {
    await labelledTankPayload();
    await db.customStatement(
      "UPDATE dive_tanks SET tank_name = 'Swift GPS' WHERE id = 'tank'",
    );
    final local = (await serializer.fetchRecord('diveTanks', 'tank'))!;
    final payload = payloadOf(
      SyncData(
        diveTanks: [
          {
            ...local,
            'startPressure': 210.0,
            'updatedAt': peerUpdatedAt(),
            'hlc': peerHlc(),
          },
        ],
      ),
    );
    final dir = await Directory.systemTemp.createTemp('legacy_tank_name');
    addTearDown(() => dir.delete(recursive: true));
    final file = File(p.join(dir.path, 'base.json'));
    await file.writeAsBytes(utf8.encode(jsonEncode(payload.toJson())));

    await buildService().debugApplyBaseFile(file.path);

    final row = await (db.select(
      db.diveTanks,
    )..where((t) => t.id.equals('tank'))).getSingle();
    expect(row.startPressure, 210.0);
    expect(row.tankName, 'Swift GPS');
  });

  group('after a sync from a peer whose build is now known', () {
    /// A cylinder an older or newer peer named after its transmitter before
    /// this device upgraded, which the upgrade left as it was.
    Future<void> namedByPeer() async {
      await labelledTankPayload();
      // Applied by sync from that peer, as the change log records it.
      await ChangeLogScope.run(
        db,
        source: ChangeLogSource.sync,
        deviceId: 'peer-dev',
        body: () => db.customStatement(
          "UPDATE dive_tanks SET tank_name = 'Swift GPS', "
          "hlc = '${peerHlc()}' WHERE id = 'tank'",
        ),
      );
    }

    test('an older peer\'s filed label is cleared, filed under sync in the '
        'change log rather than as the diver\'s own edit', () async {
      await namedByPeer();

      await buildService().applyNearbyPayload(
        payloadOf(const SyncData()),
        lastSync: null,
        peerDeviceId: 'peer-dev',
        peerSchemaVersion: transmitterLabelClearSchemaVersion - 1,
      );

      expect(await nameNow(), isNull);
      await ChangeLogRepository().settleAll();
      final clear = await db
          .customSelect(
            'SELECT o.source AS source FROM change_log_events e '
            'JOIN change_log_operations o ON o.id = e.operation_id '
            "WHERE e.table_name = 'dive_tanks' AND e.record_id = 'tank' "
            'ORDER BY e.id DESC LIMIT 1',
          )
          .getSingle();
      expect(clear.read<String>('source'), ChangeLogSource.sync.name);
    });

    test('a filed label whose transmitter entry arrives later is cleared '
        'then, not marked done before it', () async {
      await namedByPeer();
      final entry = (await serializer.fetchRecord('transmitters', 'swift'))!;
      await db.customStatement("DELETE FROM transmitters WHERE id = 'swift'");
      final service = buildService();
      Future<void> syncFromOlderPeer(SyncData data) =>
          service.applyNearbyPayload(
            payloadOf(data),
            lastSync: null,
            peerDeviceId: 'peer-dev',
            peerSchemaVersion: transmitterLabelClearSchemaVersion - 1,
          );

      await syncFromOlderPeer(const SyncData());
      expect(await nameNow(), 'Swift GPS', reason: 'no entry names it yet');

      await syncFromOlderPeer(SyncData(transmitters: [entry]));
      expect(await nameNow(), isNull);
    });

    test('a name chosen here is kept when an older peer edits only the '
        'cylinder\'s pressure', () async {
      await labelledTankPayload();
      await db.customStatement(
        "UPDATE dive_tanks SET tank_name = 'Swift GPS' WHERE id = 'tank'",
      );
      final local = (await serializer.fetchRecord('diveTanks', 'tank'))!;

      await buildService().applyNearbyPayload(
        payloadOf(
          SyncData(
            diveTanks: [
              {
                ...local,
                'startPressure': 210.0,
                'updatedAt': peerUpdatedAt(),
                'hlc': peerHlc(),
              },
            ],
          ),
        ),
        lastSync: null,
        peerDeviceId: 'peer-dev',
        peerSchemaVersion: transmitterLabelClearSchemaVersion - 1,
      );

      final row = await (db.select(
        db.diveTanks,
      )..where((t) => t.id.equals('tank'))).getSingle();
      expect(row.startPressure, 210.0);
      expect(row.tankName, 'Swift GPS');
    });

    test('a newer peer\'s chosen name is kept', () async {
      await namedByPeer();

      await buildService().applyNearbyPayload(
        payloadOf(const SyncData()),
        lastSync: null,
        peerDeviceId: 'peer-dev',
        peerSchemaVersion: AppDatabase.currentSchemaVersion,
      );

      expect(await nameNow(), 'Swift GPS');
    });
  });

  test('a label filed as a name in an older base file is cleared', () async {
    final payload = await labelledTankPayload();
    final dir = await Directory.systemTemp.createTemp('legacy_tank_name');
    addTearDown(() => dir.delete(recursive: true));
    final file = File(p.join(dir.path, 'base.json'));
    await file.writeAsBytes(utf8.encode(jsonEncode(payload.toJson())));

    await buildService().debugApplyBaseFile(file.path);

    expect(await nameNow(), isNull);
  });
}
