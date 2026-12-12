import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/event_scope_tombstone.dart';
import 'package:submersion/core/services/sync/hlc.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_service.dart';

import '../../../../helpers/fake_cloud_storage_provider.dart';
import '../../../../helpers/peer_pull.dart';
import '../../../../helpers/test_database.dart';

/// A re-parse here must not undo what another device did to the dive before
/// the two synced, and two devices that re-parse the same dive must end with
/// one copy of each rewritten row, not two.
void main() {
  late AppDatabase db;
  late SyncDataSerializer serializer;

  const nowMs = 1768471200000; // 2026-01-15 10:00 UTC

  setUp(() async {
    db = await setUpTestDatabase();
    serializer = SyncDataSerializer();
  });

  tearDown(() async => tearDownTestDatabase());

  /// A single-computer dive on [on]: its profile, a cylinder the parse keeps
  /// and one it drops, one computer event and one gas switch.
  Future<void> seedDive(AppDatabase on) async {
    await on
        .into(on.dives)
        .insert(
          const DivesCompanion(
            id: Value('d1'),
            diveDateTime: Value(nowMs),
            createdAt: Value(nowMs),
            updatedAt: Value(nowMs),
          ),
        );
    for (final id in ['c1', 'c2']) {
      await on
          .into(on.diveComputers)
          .insert(
            DiveComputersCompanion(
              id: Value(id),
              name: Value(id),
              createdAt: const Value(nowMs),
              updatedAt: const Value(nowMs),
            ),
          );
    }
    final now = DateTime.fromMillisecondsSinceEpoch(nowMs);
    await on
        .into(on.diveDataSources)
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
    for (final (id, index) in [('kept', 0), ('gone', 5)]) {
      await on
          .into(on.diveTanks)
          .insert(
            DiveTanksCompanion(
              id: Value(id),
              diveId: const Value('d1'),
              computerId: const Value('c1'),
              tankOrder: Value(index),
              sourceTankIndex: Value(index),
              startPressure: const Value(180),
            ),
          );
    }
    await on
        .into(on.diveProfileEvents)
        .insert(
          const DiveProfileEventsCompanion(
            id: Value('old-event'),
            diveId: Value('d1'),
            computerId: Value('c1'),
            timestamp: Value(30),
            eventType: Value('bookmark'),
            createdAt: Value(nowMs),
          ),
        );
    await on
        .into(on.gasSwitches)
        .insert(
          const GasSwitchesCompanion(
            id: Value('old-switch'),
            diveId: Value('d1'),
            timestamp: Value(10),
            tankId: Value('kept'),
            computerId: Value('c1'),
            createdAt: Value(nowMs),
          ),
        );
    await SyncRepository(
      database: on,
    ).markRecordPending(entityType: 'dives', recordId: 'd1', localUpdatedAt: 1);
  }

  Future<void> addAnnotation(AppDatabase on) => on
      .into(on.diveProfileEvents)
      .insert(
        const DiveProfileEventsCompanion(
          id: Value('ann-1'),
          diveId: Value('d1'),
          timestamp: Value(90),
          eventType: Value('annotation'),
          source: Value('user'),
          description: Value('felt sick'),
          createdAt: Value(nowMs),
        ),
      );

  /// Clears what a publish staged, as a device does once it has synced.
  Future<void> publishEverything() =>
      db.customStatement('DELETE FROM sync_records');

  /// Two cylinders, the second one new to the dive, a switch onto it and
  /// pressure for both.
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
    gasMixes: [
      pigeon.GasMix(index: 0, o2Percent: 32, hePercent: 0),
      pigeon.GasMix(index: 1, o2Percent: 99, hePercent: 0),
    ],
    tanks: [
      pigeon.TankInfo(
        index: 0,
        gasMixIndex: 0,
        startPressureBar: 200,
        endPressureBar: 50,
      ),
      pigeon.TankInfo(
        index: 1,
        gasMixIndex: 1,
        startPressureBar: 200,
        endPressureBar: 150,
      ),
    ],
    samples: [
      for (final (t, depth, mix, bar) in [
        (0, 0.0, 0, 200.0),
        (120, 25.0, 0, 150.0),
        (180, 6.0, 1, 200.0),
        (240, 5.0, 1, 190.0),
      ])
        pigeon.ProfileSample(
          timeSeconds: t,
          depthMeters: depth,
          gasMixIndex: mix,
          pressureBar: bar,
          tankIndex: mix,
        ),
    ],
    events: [pigeon.DiveEvent(timeSeconds: 60, type: 'bookmark')],
  );

  Future<void> reparse({AppDatabase? on, String? version}) =>
      ReparseService(db: on ?? db).applyParsedUpdate(
        diveId: 'd1',
        sourceRowId: 'src-1',
        parsed: parsedDive(),
        descriptorVendor: null,
        descriptorProduct: null,
        descriptorModel: null,
        libdivecomputerVersion: version,
        registerTransmitters: false,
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

  /// [record] as another device wrote it a moment after [record]'s clock.
  Map<String, dynamic> editedOnPhone(
    Map<String, dynamic> record,
    Map<String, dynamic> changes,
  ) {
    final clock = Hlc.parse(record['hlc'] as String);
    return {
      ...record,
      ...changes,
      'hlc': Hlc(clock.physicalTime + 1, 0, 'phone').toString(),
    };
  }

  group('event tombstones', () {
    test(
      'the scope names the re-parsed computer, not the whole dive',
      () async {
        await seedDive(db);

        await reparse();

        final scopes = [
          for (final t in await db.select(db.deletionLog).get())
            if (t.entityType == EventScopeTombstone.entityType) t.recordId,
        ];
        expect(scopes, ['d1|c1']);
      },
    );

    test('another computer\'s events a peer added to the dive survive a '
        're-parse here', () async {
      // The phone combined a second computer's dive into this one; this
      // device, not yet synced, still sees one source and re-parses it.
      addTearDown(SyncClock.instance.reset);
      await seedDive(db);
      await SyncRepository(database: db).markRecordPending(
        entityType: 'diveProfileEvents',
        recordId: 'old-event',
        localUpdatedAt: 1,
      );
      await publishEverything();
      final published = (await serializer.fetchRecord(
        'diveProfileEvents',
        'old-event',
      ))!;
      // Written on the phone before this device re-parses.
      final phoneEvent = editedOnPhone(published, {
        'id': 'c2-event',
        'computerId': 'c2',
        'timestamp': 45,
      });
      await Future<void>.delayed(const Duration(milliseconds: 5));

      await reparse();
      final result = await pullPeerPayload(
        FakeCloudStorageProvider(),
        SyncData(diveProfileEvents: [phoneEvent]),
      );

      expect(result.status, isNot(SyncResultStatus.error));
      final ids = {
        for (final e in await db.select(db.diveProfileEvents).get()) e.id,
      };
      expect(ids, contains('c2-event'));
    });

    test('an event with no computer that the re-parse deletes is tombstoned '
        'by its own id', () async {
      await seedDive(db);
      await db
          .into(db.diveProfileEvents)
          .insert(
            const DiveProfileEventsCompanion(
              id: Value('legacy-event'),
              diveId: Value('d1'),
              timestamp: Value(20),
              eventType: Value('bookmark'),
              createdAt: Value(nowMs),
            ),
          );

      await reparse();

      final tombstones = {
        for (final t in await db.select(db.deletionLog).get())
          (t.entityType, t.recordId),
      };
      expect(tombstones, contains(('diveProfileEvents', 'legacy-event')));
      expect(
        tombstones,
        isNot(contains((EventScopeTombstone.entityType, 'd1'))),
      );
    });
  });

  group('the diver\'s annotations', () {
    test('a re-parse neither re-stamps nor stages them', () async {
      await seedDive(db);
      await addAnnotation(db);
      await SyncRepository(database: db).markRecordPending(
        entityType: 'diveProfileEvents',
        recordId: 'ann-1',
        localUpdatedAt: 1,
      );
      await publishEverything();
      final before = await hlcOf('dive_profile_events', 'ann-1');

      await reparse();

      expect(await pending('diveProfileEvents'), isNot(contains('ann-1')));
      expect(await hlcOf('dive_profile_events', 'ann-1'), before);
    });

    test('a peer\'s move of one survives a re-parse here', () async {
      addTearDown(SyncClock.instance.reset);
      await seedDive(db);
      await addAnnotation(db);
      await SyncRepository(database: db).markRecordPending(
        entityType: 'diveProfileEvents',
        recordId: 'ann-1',
        localUpdatedAt: 1,
      );
      await publishEverything();
      final published = (await serializer.fetchRecord(
        'diveProfileEvents',
        'ann-1',
      ))!;
      final moved = editedOnPhone(published, {'timestamp': 300});
      await Future<void>.delayed(const Duration(milliseconds: 5));

      await reparse();
      final result = await pullPeerPayload(
        FakeCloudStorageProvider(),
        SyncData(diveProfileEvents: [moved]),
      );

      expect(result.status, isNot(SyncResultStatus.error));
      final row = await (db.select(
        db.diveProfileEvents,
      )..where((t) => t.id.equals('ann-1'))).getSingle();
      expect(row.timestamp, 300);
    });
  });

  group('the source row', () {
    test('a re-parse that would only record a new libdivecomputer version '
        'writes nothing, so it keeps its clock and stages nothing', () async {
      await seedDive(db);
      await reparse(version: '0.8.0');
      await publishEverything();
      final before = await hlcOf('dive_data_sources', 'src-1');

      await reparse(version: '0.9.1');

      final row = await (db.select(
        db.diveDataSources,
      )..where((t) => t.id.equals('src-1'))).getSingle();
      // Recorded with the row's next real change: a write without a clock
      // breaks #2644, and one with a clock undoes a peer's primary switch.
      expect(row.libdivecomputerVersion, '0.8.0');
      expect(await pending('diveDataSources'), isEmpty);
      expect(await hlcOf('dive_data_sources', 'src-1'), before);
    });

    test('a peer\'s primary switch survives a re-parse here after an app '
        'update', () async {
      addTearDown(SyncClock.instance.reset);
      await seedDive(db);
      await reparse(version: '0.8.0');
      await publishEverything();
      final published = (await serializer.fetchRecord(
        'diveDataSources',
        'src-1',
      ))!;
      // The phone combined a second computer's dive into this one and made
      // that computer's source the primary.
      final demoted = editedOnPhone(published, {'isPrimary': false});
      final promoted = editedOnPhone(published, {
        'id': 'src-2',
        'computerId': 'c2',
        'isPrimary': true,
      });
      await Future<void>.delayed(const Duration(milliseconds: 5));

      await reparse(version: '0.9.1');
      final result = await pullPeerPayload(
        FakeCloudStorageProvider(),
        SyncData(diveDataSources: [demoted, promoted]),
      );

      expect(result.status, isNot(SyncResultStatus.error));
      final row = await (db.select(
        db.diveDataSources,
      )..where((t) => t.id.equals('src-1'))).getSingle();
      expect(row.isPrimary, isFalse);
    });
  });

  group('two devices re-parsing the same dive', () {
    Future<Map<String, Set<String>>> rewrittenIds(AppDatabase on) async {
      Future<Set<String>> idsOf(String table) async => {
        for (final r
            in await on
                .customSelect(
                  'SELECT id FROM $table WHERE dive_id = ?',
                  variables: [Variable.withString('d1')],
                )
                .get())
          r.read<String>('id'),
      };
      return {
        for (final table in [
          'dive_profile_series',
          'gas_switches',
          'tank_pressure_series',
          'dive_tanks',
        ])
          table: await idsOf(table),
      };
    }

    test('write the same ids, so sync keeps one copy of each row', () async {
      final phone = createTestDatabase();
      addTearDown(phone.close);
      await seedDive(db);
      await seedDive(phone);

      await reparse();
      await reparse(on: phone);

      final here = await rewrittenIds(db);
      expect(here['dive_profile_series'], hasLength(1));
      expect(here['gas_switches'], isNotEmpty);
      expect(here['tank_pressure_series'], hasLength(2));
      expect(here['dive_tanks'], hasLength(2), reason: 'one gained');
      expect(await rewrittenIds(phone), here);
    });

    test('write the same event ids for a source whose computer was deleted, '
        'so sync keeps one copy of each event', () async {
      // With no computer there is no scope tombstone: each replaced event
      // is tombstoned by its own id, and random ids for the fresh ones
      // would leave both devices' copies after the two synced.
      Future<void> deleteComputer(AppDatabase on) async {
        await on.customStatement(
          "UPDATE dive_data_sources SET computer_id = NULL WHERE id = 'src-1'",
        );
        for (final table in ['dive_tanks', 'dive_profile_events']) {
          await on.customStatement('UPDATE $table SET computer_id = NULL');
        }
      }

      Future<Set<String>> eventIds(AppDatabase on) async => {
        for (final e in await on.select(on.diveProfileEvents).get()) e.id,
      };

      final phone = createTestDatabase();
      addTearDown(phone.close);
      await seedDive(db);
      await seedDive(phone);
      await deleteComputer(db);
      await deleteComputer(phone);

      await reparse();
      await reparse(on: phone);

      final here = await eventIds(db);
      expect(here, hasLength(1));
      expect(here, isNot(contains('old-event')));
      expect(await eventIds(phone), here);

      // A second re-parse steps past the id it just tombstoned.
      await reparse();
      final tombstoned = {
        for (final t in await db.select(db.deletionLog).get())
          if (t.entityType == 'diveProfileEvents') t.recordId,
      };
      expect(tombstoned, containsAll(here));
      expect((await eventIds(db)).intersection(tombstoned), isEmpty);
    });

    test('a second re-parse never reuses an id it tombstoned', () async {
      await seedDive(db);
      await reparse();
      final first = await rewrittenIds(db);

      await reparse();

      final second = await rewrittenIds(db);
      final tombstoned = {
        for (final t in await db.select(db.deletionLog).get()) t.recordId,
      };
      for (final table in ['dive_profile_series', 'tank_pressure_series']) {
        expect(second[table]!.intersection(tombstoned), isEmpty);
        expect(second[table]!.intersection(first[table]!), isEmpty);
      }
    });
  });
}
