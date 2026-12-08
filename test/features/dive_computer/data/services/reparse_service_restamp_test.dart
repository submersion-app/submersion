import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/hlc.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_service.dart';

import '../../../../helpers/fake_cloud_storage_provider.dart';
import '../../../../helpers/peer_pull.dart';
import '../../../../helpers/test_database.dart';

/// A re-parse stamps and stages only the rows whose values it changed (issue
/// #5529). Dives, their source rows and their cylinders resolve whole-row by
/// clock, so a fresh stamp on a row the parse left as it was makes this
/// device's copy beat an edit made on another device that has not synced
/// yet, and a bulk re-parse did that to every dive in the logbook.
void main() {
  late AppDatabase db;
  late ReparseService service;
  late SyncDataSerializer serializer;

  const nowMs = 1768471200000; // 2026-01-15 10:00 UTC

  setUp(() async {
    db = await setUpTestDatabase();
    service = ReparseService(db: db);
    serializer = SyncDataSerializer();
  });

  tearDown(() async => tearDownTestDatabase());

  /// A single-computer dive with the computer's cylinder and one the diver
  /// added by hand, which no parse writes.
  Future<void> seedDive() async {
    await db
        .into(db.dives)
        .insert(
          const DivesCompanion(
            id: Value('d1'),
            diveDateTime: Value(nowMs),
            createdAt: Value(nowMs),
            updatedAt: Value(nowMs),
          ),
        );
    await db
        .into(db.diveComputers)
        .insert(
          const DiveComputersCompanion(
            id: Value('c1'),
            name: Value('Perdix'),
            createdAt: Value(nowMs),
            updatedAt: Value(nowMs),
          ),
        );
    final now = DateTime.fromMillisecondsSinceEpoch(nowMs);
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion(
            id: const Value('src-1'),
            diveId: const Value('d1'),
            computerId: const Value('c1'),
            isPrimary: const Value(true),
            sourceFormat: const Value('dive_computer'),
            importedAt: Value(now),
            createdAt: Value(now),
          ),
        );
    await db
        .into(db.diveTanks)
        .insert(
          const DiveTanksCompanion(
            id: Value('computers'),
            diveId: Value('d1'),
            computerId: Value('c1'),
            tankOrder: Value(0),
            sourceTankIndex: Value(0),
            startPressure: Value(180),
          ),
        );
    // The diver's stage: no source index, at an order the parse never
    // reports, so the re-parse keeps it and writes nothing to it. Already
    // attributed to the dive's one source, as any earlier write leaves it
    // (attributeTankSources), so this is a dive at rest.
    await db
        .into(db.diveTanks)
        .insert(
          const DiveTanksCompanion(
            id: Value('divers-stage'),
            diveId: Value('d1'),
            tankOrder: Value(3),
            tankName: Value('Stage'),
            sourceId: Value('src-1'),
            o2Percent: Value(50),
          ),
        );
    final sync = SyncRepository(database: db);
    await sync.markRecordPending(
      entityType: 'dives',
      recordId: 'd1',
      localUpdatedAt: 1,
    );
    for (final id in ['computers', 'divers-stage']) {
      await sync.markRecordPending(
        entityType: 'diveTanks',
        recordId: id,
        localUpdatedAt: 1,
      );
    }
  }

  /// Records the watermark a device keeps after publishing everything so
  /// far, and clears what that publish staged.
  Future<String> publishEverything() async {
    final base = await serializer.exportChangeset(
      deviceId: 'test-device',
      hlcWatermark: null,
      deletions: await db.select(db.deletionLog).get(),
    );
    await db.customStatement('DELETE FROM sync_records');
    return base.toHlc!;
  }

  pigeon.ParsedDive parsedDive() => pigeon.ParsedDive(
    fingerprint: 'fp',
    dateTimeYear: 2026,
    dateTimeMonth: 1,
    dateTimeDay: 15,
    dateTimeHour: 10,
    dateTimeMinute: 0,
    dateTimeSecond: 0,
    maxDepthMeters: 25,
    avgDepthMeters: 14,
    durationSeconds: 3000,
    gasMixes: [pigeon.GasMix(index: 0, o2Percent: 32, hePercent: 0)],
    tanks: [
      pigeon.TankInfo(
        index: 0,
        gasMixIndex: 0,
        startPressureBar: 200,
        endPressureBar: 50,
      ),
    ],
    samples: [
      pigeon.ProfileSample(timeSeconds: 0, depthMeters: 0, gasMixIndex: 0),
      pigeon.ProfileSample(timeSeconds: 120, depthMeters: 25, gasMixIndex: 0),
      pigeon.ProfileSample(timeSeconds: 2900, depthMeters: 5, gasMixIndex: 0),
      pigeon.ProfileSample(timeSeconds: 3000, depthMeters: 0, gasMixIndex: 0),
    ],
    events: [pigeon.DiveEvent(timeSeconds: 60, type: 'bookmark')],
  );

  Future<void> reparse() => service.applyParsedUpdate(
    diveId: 'd1',
    sourceRowId: 'src-1',
    parsed: parsedDive(),
    descriptorVendor: null,
    descriptorProduct: null,
    descriptorModel: null,
    libdivecomputerVersion: null,
  );

  Future<String?> hlcOf(String table, String id) async =>
      (await db
              .customSelect(
                'SELECT hlc FROM $table WHERE id = ?',
                variables: [Variable.withString(id)],
              )
              .getSingle())
          .read<String?>('hlc');

  Future<Set<String>> pending(String entityType) async => {
    for (final r in await db.select(db.syncRecords).get())
      if (r.entityType == entityType) r.recordId,
  };

  test('a cylinder the diver added is neither stamped nor staged', () async {
    await seedDive();
    await publishEverything();
    final before = await hlcOf('dive_tanks', 'divers-stage');

    await reparse();

    expect(
      await pending('diveTanks'),
      contains('computers'),
      reason: 'the parse rewrote the computer cylinder\'s pressures',
    );
    expect(await pending('diveTanks'), isNot(contains('divers-stage')));
    expect(await hlcOf('dive_tanks', 'divers-stage'), before);
  });

  test('a re-parse that changes nothing stamps and stages nothing on the '
      'dive, its source or its cylinders', () async {
    await seedDive();
    await reparse();
    await publishEverything();
    final dive = await hlcOf('dives', 'd1');
    final source = await hlcOf('dive_data_sources', 'src-1');
    final computers = await hlcOf('dive_tanks', 'computers');

    await reparse();

    expect(await pending('dives'), isEmpty);
    expect(await pending('diveDataSources'), isEmpty);
    expect(await pending('diveTanks'), isEmpty);
    expect(await hlcOf('dives', 'd1'), dive);
    expect(await hlcOf('dive_data_sources', 'src-1'), source);
    expect(await hlcOf('dive_tanks', 'computers'), computers);
  });

  test('a peer\'s unsynced edit to the dive survives a re-parse that '
      'changed nothing', () async {
    addTearDown(SyncClock.instance.reset);
    await seedDive();
    await reparse();
    await publishEverything();
    final published = (await serializer.fetchRecord('dives', 'd1'))!;
    final publishedClock = Hlc.parse(published['hlc'] as String);
    // The diver adds notes on their phone after this device last synced,
    // then re-parses the library here before the phone syncs.
    final phoneEdit = {
      ...published,
      'notes': 'Turtle at the wall',
      'hlc': Hlc(publishedClock.physicalTime + 1, 0, 'phone').toString(),
    };
    await Future<void>.delayed(const Duration(milliseconds: 5));

    await reparse();
    final result = await pullPeerPayload(
      FakeCloudStorageProvider(),
      SyncData(dives: [phoneEdit]),
    );

    expect(result.status, isNot(SyncResultStatus.error));
    final dive = await (db.select(
      db.dives,
    )..where((t) => t.id.equals('d1'))).getSingle();
    expect(dive.notes, 'Turtle at the wall');
  });

  test('a re-parse that changes the dive still stages it', () async {
    await seedDive();
    await reparse();
    final watermark = await publishEverything();
    // The stored summary no longer matches the parse, as after a parser fix.
    await db.customStatement("UPDATE dives SET max_depth = 24 WHERE id = 'd1'");

    await reparse();

    expect(await pending('dives'), {'d1'});
    expect((await hlcOf('dives', 'd1'))!.compareTo(watermark), greaterThan(0));
  });
}
