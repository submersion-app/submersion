import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/nearby/nearby_peer_store.dart';
import 'package:submersion/core/services/nearby/nearby_sync_engine.dart';
import 'package:submersion/core/services/sync/changeset_log/peer_cursor_store.dart';
import 'package:submersion/core/services/sync/changeset_log/publish_state_store.dart';
import 'package:submersion/core/services/sync/held_media_store.dart';
import 'package:submersion/core/services/sync/library_epoch_store.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_component_repository.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';

import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late SyncRepository repo;
  late SyncDataSerializer serializer;
  late NearbyPeerStore peers;
  late LibraryEpochStore epochs;
  late DatabaseNearbySyncEngine engine;

  setUp(() async {
    db = await setUpTestDatabase();
    SharedPreferences.setMockInitialValues({});
    repo = SyncRepository();
    serializer = SyncDataSerializer();
    peers = NearbyPeerStore(db);
    epochs = LibraryEpochStore(await SharedPreferences.getInstance());
    engine = DatabaseNearbySyncEngine(
      syncService: () =>
          SyncService(syncRepository: repo, serializer: serializer),
      serializer: serializer,
      syncRepository: repo,
      peerCursors: PeerCursorStore(db),
      publishStates: PublishStateStore(db),
      peers: peers,
      epochStore: epochs,
      database: db,
      resolveIdentity: () async =>
          (id: await repo.getDeviceId(), name: 'Phone', appVersion: '1.8.4'),
    );
  });
  tearDown(() async {
    SyncCoordinator.reset();
    await tearDownTestDatabase();
  });

  /// A one-dive payload, as a peer would send it, then the dive removed
  /// locally without a tombstone so applying it has something to do.
  Future<SyncPayload> peerPayloadWithOneDive() async {
    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: 'd1', diveNumber: 1),
    );
    final payload = await serializer.exportChangeset(
      deviceId: 'peer',
      hlcWatermark: null,
      deletions: const [],
    );
    await db.customStatement("DELETE FROM dives WHERE id = 'd1'");
    // The local create marked d1 pending; a pending row is a local edit in
    // flight, which the merge must not overwrite.
    await repo.clearAllSyncRecords();
    return payload;
  }

  test('identity carries the device, schema, floor, epoch and dives', () async {
    var id = await engine.identity();
    expect(id.deviceId, await repo.getDeviceId());
    expect(id.deviceName, 'Phone');
    expect(id.schemaVersion, AppDatabase.currentSchemaVersion);
    expect(id.schemaFloor, AppDatabase.minimumCompatibleSchemaVersion);
    expect(id.epochId, isNull);
    expect(id.hasDives, isFalse);

    await engine.adoptEpoch('epoch-x');
    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: 'd9', diveNumber: 9),
    );
    id = await engine.identity();
    expect(id.epochId, 'epoch-x');
    expect(id.hasDives, isTrue);
  });

  test(
    'adoptEpoch stores the marker in the prefs store and the repository',
    () async {
      await engine.adoptEpoch('epoch-y');
      expect(epochs.lastAcceptedEpochId, 'epoch-y');
      expect(epochs.lastAcceptedMarker!.deviceId, await repo.getDeviceId());
      expect(await repo.getLastAcceptedEpochId(), 'epoch-y');
    },
  );

  test('applyPayload merges a dive and reports recordsApplied', () async {
    final payload = await peerPayloadWithOneDive();
    await peers.upsertPaired(
      peerDeviceId: 'peer',
      displayName: 'Laptop',
      pairedAt: 1,
    );
    final r = await engine.applyPayload(payload, peerDeviceId: 'peer');
    expect(r.recordsApplied, greaterThanOrEqualTo(1));
    final rows = await db
        .customSelect("SELECT id FROM dives WHERE id = 'd1'")
        .get();
    expect(rows, hasLength(1));
  });

  test('applyPayload waits for a running SyncCoordinator body', () async {
    final payload = await peerPayloadWithOneDive();
    final gate = Completer<void>();
    final running = SyncCoordinator.run(() => gate.future);
    var applied = false;
    final apply = engine
        .applyPayload(payload, peerDeviceId: 'peer')
        .then((_) => applied = true);
    await pumpEventQueue();
    expect(applied, isFalse);
    gate.complete();
    await running;
    await apply;
    expect(applied, isTrue);
  });

  test('recordApplied writes the nearby cursor, marks synced and pulls the '
      'cloud watermark back', () async {
    await peers.upsertPaired(
      peerDeviceId: 'peer',
      displayName: 'Laptop',
      pairedAt: 1,
    );
    await PublishStateStore(db).upsert(
      const LocalPublishStatesCompanion(
        provider: Value('icloud'),
        headSeq: Value(3),
        publishedHlcHigh: Value('000000000000900:000000:me'),
        updatedAt: Value(1),
      ),
    );
    await engine.recordApplied(
      peerDeviceId: 'peer',
      appliedHlcHigh: '000000000000800:000000:peer',
      lowestAppliedHlc: '000000000000500:000002:peer',
    );
    final cursor = await PeerCursorStore(db).get('peer', 'nearby');
    expect(cursor!.appliedHlcHigh, '000000000000800:000000:peer');
    expect(cursor.lastSeqApplied, 0);
    expect(
      (await PublishStateStore(db).get('icloud'))!.relayFloorHlc,
      '000000000000500:000002:',
    );
    // The session's lastSync stays put until the whole session ends: the
    // manager stamps it then, so both directions merge against one value.
    expect((await peers.get('peer'))!.lastSyncedAt, isNull);
  });

  test(
    'recordApplied for a peer unpaired meanwhile writes no cursor',
    () async {
      await engine.recordApplied(
        peerDeviceId: 'gone',
        appliedHlcHigh: '000000000000800:000000:gone',
        lowestAppliedHlc: null,
      );
      expect(await PeerCursorStore(db).get('gone', 'nearby'), isNull);
    },
  );

  test('lowestClockOf finds the oldest clock a writer has here', () async {
    await db.customStatement(
      'INSERT INTO tags (id, name, created_at, updated_at, hlc) VALUES '
      "('t1', 'A', 0, 0, '000000000000300:000000:w1'), "
      "('t2', 'B', 0, 0, '000000000000100:000000:w1'), "
      "('t3', 'C', 0, 0, '000000000000050:000000:w2')",
    );
    expect(await engine.lowestClockOf('w1'), '000000000000100:000000:w1');
    expect(await engine.lowestClockOf('nobody'), isNull);
  });

  test('recordPeerAck stores what the peer has of mine', () async {
    await peers.upsertPaired(
      peerDeviceId: 'peer',
      displayName: 'Laptop',
      pairedAt: 1,
    );
    await engine.recordPeerAck(
      peerDeviceId: 'peer',
      peerAppliedHlcHigh: '000000000000700:000000:me',
    );
    expect(
      (await peers.get('peer'))!.peerAppliedHlcHigh,
      '000000000000700:000000:me',
    );
    expect((await peers.get('peer'))!.lastSyncedAt, isNull);
  });

  test('exportDelta carries rows above the watermark and the epoch', () async {
    await engine.adoptEpoch('epoch-z');
    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: 'd1', diveNumber: 1),
    );
    final first = await serializer.fetchRecord('dives', 'd1');
    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: 'd2', diveNumber: 2),
    );
    final delta = await engine.exportDelta(first!['hlc'] as String);
    expect(delta.data.dives.map((d) => d['id']), ['d2']);
    expect(delta.epochId, 'epoch-z');
    expect(SyncDataSerializer.checksumIsValid(delta), isTrue);
  });

  test('a delta for a newer peer carries media held back from an older one '
      '(issue #5122)', () async {
    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: 'd0', diveNumber: 1),
    );
    final before = await serializer.fetchRecord('dives', 'd0');
    await MediaRepository().createMedia(
      MediaItem(
        id: 'clip',
        mediaType: MediaType.video,
        sourceType: MediaSourceType.localFile,
        filePath: p.join(Directory.systemTemp.path, 'clips', 'clip.mp4'),
        localPath: p.join(Directory.systemTemp.path, 'clips', 'clip.mp4'),
        retainInLibrary: true,
        takenAt: DateTime.utc(2026, 11, 1),
        createdAt: DateTime.utc(2026, 11, 1),
        updatedAt: DateTime.utc(2026, 11, 1),
      ),
    );
    // An older peer gets everything but the clip, and has it all to here.
    final older = await engine.exportDelta(
      before!['hlc'] as String,
      holdUnplacedMedia: true,
    );
    expect(older.data.media, isEmpty);
    expect(await HeldMediaStore().isHeld('clip'), isTrue);
    final clip = await serializer.fetchRecord('media', 'clip');

    // Updated, it is sent what was held back, stamped again; its next
    // delta starts after the clip's own clock.
    await engine.releaseHeldMedia();
    final newer = await engine.exportDelta(
      clip!['hlc'] as String,
      holdUnplacedMedia: false,
    );

    expect(newer.data.media.map((m) => m['id']), ['clip']);
    expect(await HeldMediaStore().isHeld('clip'), isFalse);
  });

  group('a gear part dropped for another copy (issue #6125)', () {
    const entity = 'equipmentComponents';
    const peerClock = '000000000000020:000000:phone-b';

    Map<String, dynamic> part(String id, String hlc) => {
      'id': id,
      'parentEquipmentId': 'g1',
      'componentEquipmentId': 'g2',
      'role': 'peer',
      'sortOrder': 0,
      'createdAt': 1,
      'updatedAt': 1,
      'hlc': hlc,
    };

    Future<List<String>> parts() async => [
      for (final row in await db.select(db.equipmentComponents).get()) row.id,
    ];

    setUp(() async {
      for (final id in ['g1', 'g2']) {
        await EquipmentRepository().createEquipment(
          EquipmentItem(id: id, name: id, type: EquipmentType.regulator),
        );
      }
      await serializer.upsertRecord(
        entity,
        part('w1', '000000000000010:000000:laptop-a'),
      );
    });

    test('is exported with the row that stays, and only until the peer heard '
        'of it', () async {
      expect(await engine.exportDropped(since: null), isNull);
      final before = DateTime.now().subtract(const Duration(minutes: 1));
      await serializer.upsertRecord(entity, part('w2', peerClock));

      final sent = (await engine.exportDropped(since: before))!;
      expect(sent.deletions[entity]!.map((d) => (d.id, d.hlc)), [
        ('w2', peerClock),
      ]);
      expect(sent.data.equipmentComponents.map((r) => (r['id'], r['hlc'])), [
        ('w1', peerClock),
      ]);
      expect(SyncDataSerializer.checksumIsValid(sent), isTrue);
      expect(
        await engine.exportDropped(
          since: DateTime.now().add(const Duration(minutes: 1)),
        ),
        isNull,
      );
    });

    test('so is a custom attribute', () async {
      const attributes = 'equipmentAttributes';
      for (final (id, time) in [('w1', 10), ('w2', 20)]) {
        await serializer.upsertRecord(attributes, {
          'id': id,
          'equipmentId': 'g1',
          'attrKey': 'Colour',
          'isCustom': true,
          'valueText': 'from $id',
          'sortOrder': 0,
          'createdAt': 1,
          'updatedAt': 1,
          'hlc': '0000000000000$time:000000:phone-b',
        });
      }

      final sent = (await engine.exportDropped(since: null))!;
      expect(sent.deletions[attributes]!.map((d) => d.id), ['w2']);
      expect(
        sent.data.equipmentAttributes.map((r) => (r['id'], r['valueText'])),
        [('w1', 'from w2')],
      );
    });

    test('a removal older than the part here is a conflict to answer, and '
        'is counted', () async {
      final data = SyncData.fromJson(const {});
      final result = await engine.applyPayload(
        SyncPayload(
          version: syncFormatVersion,
          exportedAt: DateTime.now().millisecondsSinceEpoch,
          deviceId: 'phone-b',
          checksum: SyncDataSerializer.checksumOf(data),
          data: data,
          deletions: const {
            entity: [
              SyncDeletion(
                id: 'w1',
                deletedAt: 5,
                hlc: '000000000000005:000000:phone-b',
              ),
            ],
          },
        ),
        peerDeviceId: 'phone-b',
      );

      expect(result.conflictsFound, 1);
      expect((await repo.getConflictRecords()).map((r) => r.recordId), ['w1']);
      expect(await parts(), ['w1']);
    });

    test('a part the diver removed is not one', () async {
      await EquipmentComponentRepository().removeComponent('w1');
      expect(await engine.exportDropped(since: null), isNull);
    });

    test('reaches a device that has the other copy, so a removal does '
        'too', () async {
      await serializer.upsertRecord(entity, part('w2', peerClock));
      final sent = (await engine.exportDropped(since: null))!;
      // The same database as that device: it got w2 from its phone.
      await db.delete(db.equipmentComponents).go();
      await db.delete(db.deletionLog).go();
      await repo.clearAllSyncRecords();
      await serializer.upsertRecord(entity, part('w2', peerClock));
      expect(await parts(), ['w2']);

      await engine.applyPayload(sent, peerDeviceId: 'laptop-a');
      expect(await parts(), ['w1']);

      final data = SyncData.fromJson(const {});
      await engine.applyPayload(
        SyncPayload(
          version: syncFormatVersion,
          exportedAt: DateTime.now().millisecondsSinceEpoch,
          deviceId: 'laptop-a',
          checksum: SyncDataSerializer.checksumOf(data),
          data: data,
          deletions: const {
            entity: [
              SyncDeletion(
                id: 'w1',
                deletedAt: 30,
                hlc: '000000000000030:000000:laptop-a',
              ),
            ],
          },
        ),
        peerDeviceId: 'laptop-a',
      );
      expect(await parts(), isEmpty);
    });
  });

  group('a link dropped for another copy of the same one goes out with the '
      'link that stays, and with no other', () {
    Map<String, dynamic> link(String id, {String dive = 'd1', String? hlc}) => {
      'id': id,
      'diveId': dive,
      'tagId': 't1',
      'createdAt': 1,
      'hlc': hlc,
    };

    // Neither has a mark or a clock that shows the peer lacks it: the later
    // clock is the one of the copy the peer has.
    for (final (name, first, second) in [
      ('without clocks', null, null),
      (
        'under the clock of the dropped one',
        '000000000000010:000000:phone-b',
        '000000000000020:000000:phone-b',
      ),
    ]) {
      test(name, () async {
        for (final dive in ['d1', 'd2']) {
          await DiveRepository().createDive(
            createTestDiveWithBottomTime(id: dive, diveNumber: 1),
          );
        }
        await db.customStatement(
          'INSERT INTO tags (id, name, created_at, updated_at, '
          "applies_to_dives) VALUES ('t1', 'Wreck', 1, 1, 1)",
        );
        await serializer.upsertRecords('diveTags', [
          link('w1', hlc: first),
          link('other', dive: 'd2', hlc: '000000000000015:000000:phone-b'),
        ]);
        expect(await engine.exportDropped(since: null), isNull);
        await serializer.upsertRecord('diveTags', link('w2', hlc: second));
        // As a publish to the cloud leaves it.
        await repo.clearAllSyncRecords();

        final sent = (await engine.exportDropped(since: null))!;
        expect(sent.data.diveTags.map((r) => r['id']), ['w1']);
        expect(sent.deletions['diveTags']!.map((d) => d.id), ['w2']);
        expect(SyncDataSerializer.checksumIsValid(sent), isTrue);
      });
    }
  });

  test('exportFull streams every row to a temp file', () async {
    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: 'd1', diveNumber: 1),
    );
    final base = await engine.exportFull();
    addTearDown(() => File(base.path).delete());
    expect(base.rowCount, greaterThan(0));
    expect(base.byteLength, greaterThan(0));

    // Gzipped as it streams, so it is never staged plain too (#4256).
    final bytes = await File(base.path).readAsBytes();
    expect(base.byteLength, bytes.length);
    final decoded =
        jsonDecode(utf8.decode(gzip.decode(bytes))) as Map<String, dynamic>;
    expect((decoded['data'] as Map)['dives'], hasLength(1));
    expect(
      SyncDataSerializer.checksumIsValid(SyncPayload.fromJson(decoded)),
      isTrue,
    );
  });

  test(
    'applyBaseFile merges a full copy and reports what it applied',
    () async {
      await DiveRepository().createDive(
        createTestDiveWithBottomTime(id: 'd1', diveNumber: 1),
      );
      final base = await engine.exportFull();
      addTearDown(() => File(base.path).delete());
      // Gone here without a tombstone or a pending edit, as if never held.
      await db.customStatement("DELETE FROM dives WHERE id = 'd1'");
      await repo.clearAllSyncRecords();

      final result = await engine.applyBaseFile(
        base.path,
        peerDeviceId: 'peer',
      );

      expect(result.recordsApplied, greaterThanOrEqualTo(1));
      expect(result.recordsFailed, 0);
      expect(result.conflictsFound, 0);
      expect((await db.select(db.dives).get()).map((d) => d.id), ['d1']);
    },
  );
}
