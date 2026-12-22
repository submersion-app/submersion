import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/export/uddf/uddf_source_attribution.dart';
import 'package:submersion/core/services/sync/event_scope_tombstone.dart';
import 'package:submersion/core/services/sync/hlc.dart';
import 'package:submersion/features/dive_import/data/services/dive_reimport_service.dart';
import 'package:submersion/features/dive_import/domain/dive_resync_failure.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_repository.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample.dart'
    as codec;
import 'package:submersion/features/dive_log/domain/entities/computer_tissue_snapshot.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;

import '../../../../helpers/removed_cylinders_fixture.dart';
import '../../../../helpers/test_database.dart';

/// `TankPressureRepository`/`DiveRepository` are zero-arg (no db injection
/// point) and always resolve through `DatabaseService.instance.database`, so
/// the test database must be registered there -- see
/// `test_database.dart`'s `setUpTestDatabase`/`tearDownTestDatabase`, the
/// same helper `tank_pressure_repository_series_writes_test.dart` uses.
void main() {
  late AppDatabase db;
  late DiveReimportService service;

  setUp(() async {
    db = await setUpTestDatabase();
    service = DiveReimportService(db: db);
  });

  tearDown(tearDownTestDatabase);

  Future<String> seedDive({
    required String notes,
    required String buddy,
  }) async {
    const diveId = 'dive-1';
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: diveId,
            diveDateTime: 1000,
            notes: Value(notes),
            buddy: Value(buddy),
            createdAt: 1000,
            updatedAt: 1000,
          ),
        );
    return diveId;
  }

  Future<void> seedTank(
    String diveId, {
    required String id,
    required int tankOrder,
    double? startPressure,
  }) async {
    await db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion.insert(
            id: id,
            diveId: diveId,
            tankOrder: Value(tankOrder),
            startPressure: Value(startPressure),
          ),
        );
  }

  test(
    'preserves existing tank ids matched by tankOrder (#276 guard)',
    () async {
      final diveId = await seedDive(notes: 'great viz', buddy: 'Alex');
      await seedTank(diveId, id: 'tank-a', tankOrder: 0, startPressure: 200);
      // Seeded via the real repository (not a raw insert) because
      // tank_pressure_series stores samples as a packed blob, not one row per
      // sample -- see the report's schema-mismatch notes.
      await TankPressureRepository().insertTankPressures(diveId, {
        'tank-a': [(timestamp: 0, pressure: 200.0)],
      });

      final result = await service.applyReimport(
        diveId: diveId,
        diveData: {
          'maxDepth': 18.0,
          'tanks': [
            {'order': 0, 'startPressure': 200.0, 'endPressure': 60.0},
          ],
        },
        now: DateTime(2026, 9, 3),
      );

      expect(result.updated, isTrue);
      final tanks = await (db.select(
        db.diveTanks,
      )..where((t) => t.diveId.equals(diveId))).get();
      expect(tanks.single.id, 'tank-a'); // NOT a fresh uuid
      final series = await (db.select(
        db.tankPressureSeries,
      )..where((t) => t.tankId.equals('tank-a'))).get();
      expect(series, isNotEmpty); // cascade did not fire
    },
  );

  test(
    'keeps a tank whose order no longer appears in the fresh parse',
    () async {
      // A stage cylinder the diver added by hand is indistinguishable from a
      // tank the old parse invented: dive_tanks carries no provenance. Issue
      // #478 exists because resync must not destroy diver edits, and the
      // dive_tanks -> gas_switches/tank_pressure_series cascade (#276) makes
      // a wrong delete unrecoverable, so an unmatched tank stays.
      final diveId = await seedDive(notes: '', buddy: '');
      await seedTank(diveId, id: 'tank-a', tankOrder: 0);
      await seedTank(diveId, id: 'tank-b', tankOrder: 1);
      await TankPressureRepository().insertTankPressures(diveId, {
        'tank-b': [(timestamp: 0, pressure: 200.0)],
      });

      await service.applyReimport(
        diveId: diveId,
        diveData: {
          'tanks': [
            {'order': 0, 'startPressure': 200.0},
          ],
        },
        now: DateTime(2026, 9, 3),
      );

      final tanks = await (db.select(
        db.diveTanks,
      )..where((t) => t.diveId.equals(diveId))).get();
      expect(tanks.map((t) => t.id), containsAll(['tank-a', 'tank-b']));
      final series = await (db.select(
        db.tankPressureSeries,
      )..where((t) => t.tankId.equals('tank-b'))).get();
      expect(series, isNotEmpty);
    },
  );

  test('inserts a brand-new tank order the old parse never had', () async {
    final diveId = await seedDive(notes: '', buddy: '');
    await seedTank(diveId, id: 'tank-a', tankOrder: 0);
    await markCylindersAccounted(db, diveId);

    await service.applyReimport(
      diveId: diveId,
      diveData: {
        'tanks': [
          {'order': 0, 'startPressure': 200.0},
          {'order': 1, 'startPressure': 207.0},
        ],
      },
      now: DateTime(2026, 9, 3),
    );

    final tanks =
        await (db.select(db.diveTanks)
              ..where((t) => t.diveId.equals(diveId))
              ..orderBy([(t) => OrderingTerm.asc(t.tankOrder)]))
            .get();
    expect(tanks.map((t) => t.id), ['tank-a', isNot('tank-a')]);
  });

  test('writes the usage duration the parse records (#1496)', () async {
    // A dive imported before v259 has no usage_duration; a resync is the
    // only way to supply what MacDive recorded.
    final diveId = await seedDive(notes: '', buddy: '');
    await seedTank(diveId, id: 'tank-a', tankOrder: 0);
    await markCylindersAccounted(db, diveId);

    await service.applyReimport(
      diveId: diveId,
      diveData: {
        'tanks': [
          {'order': 0, 'usageDuration': const Duration(minutes: 30)},
          {'order': 1, 'usageDuration': const Duration(minutes: 12)},
        ],
      },
      now: DateTime(2026, 9, 3),
    );

    final tanks =
        await (db.select(db.diveTanks)
              ..where((t) => t.diveId.equals(diveId))
              ..orderBy([(t) => OrderingTerm.asc(t.tankOrder)]))
            .get();
    expect(tanks.map((t) => t.usageDuration), [30 * 60, 12 * 60]);
  });

  test('keeps a stored usage duration the parse does not report', () async {
    final diveId = await seedDive(notes: '', buddy: '');
    await seedTank(diveId, id: 'tank-a', tankOrder: 0);
    await db.customStatement('UPDATE dive_tanks SET usage_duration = 1500');

    await service.applyReimport(
      diveId: diveId,
      diveData: {
        'tanks': [
          {'order': 0, 'startPressure': 200.0},
        ],
      },
      now: DateTime(2026, 9, 3),
    );

    final tank = await db.select(db.diveTanks).getSingle();
    expect(tank.usageDuration, 1500);
  });

  test('a brand-new tank takes the file\'s source (#2716)', () async {
    final diveId = await seedDive(notes: '', buddy: '');
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion.insert(
            id: 'src-file',
            diveId: diveId,
            importedAt: DateTime.utc(2026),
            createdAt: DateTime.utc(2026),
          ).copyWith(isPrimary: const Value(true)),
        );
    await seedTank(diveId, id: 'tank-a', tankOrder: 0);
    await markCylindersAccounted(db, diveId, sourceId: 'src-file');

    await service.applyReimport(
      diveId: diveId,
      diveData: {
        'tanks': [
          {'order': 0, 'startPressure': 200.0},
          {'order': 1, 'startPressure': 207.0},
        ],
      },
      now: DateTime(2026, 9, 3),
    );

    final tanks = await (db.select(
      db.diveTanks,
    )..where((t) => t.diveId.equals(diveId))).get();
    expect(tanks, hasLength(2));
    expect(tanks.map((t) => t.sourceId), everyElement('src-file'));
  });

  test(
    'updates computer-authored dive fields but preserves notes/buddy',
    () async {
      final diveId = await seedDive(notes: 'great viz', buddy: 'Alex');

      await service.applyReimport(
        diveId: diveId,
        diveData: {'maxDepth': 22.5, 'avgDepth': 12.0},
        now: DateTime(2026, 9, 3),
      );

      final dive = await (db.select(
        db.dives,
      )..where((t) => t.id.equals(diveId))).getSingle();
      expect(dive.maxDepth, 22.5);
      expect(dive.avgDepth, 12.0);
      expect(dive.notes, 'great viz');
      expect(dive.buddy, 'Alex');
    },
  );

  test('rebuilds gas switches against the preserved tank id', () async {
    final diveId = await seedDive(notes: '', buddy: '');
    await seedTank(diveId, id: 'tank-a', tankOrder: 0);
    await db
        .into(db.gasSwitches)
        .insert(
          GasSwitchesCompanion.insert(
            id: 'gs-old',
            diveId: diveId,
            tankId: 'tank-a',
            timestamp: 0,
            createdAt: 0,
          ),
        );

    await service.applyReimport(
      diveId: diveId,
      diveData: {
        'tanks': [
          {'order': 0, 'startPressure': 200.0},
        ],
        'gasSwitches': [
          {'timestamp': 300, 'tankIndex': 0},
          {'timestamp': 600, 'tankIndex': 0},
        ],
      },
      now: DateTime(2026, 9, 3),
    );

    final switches = await (db.select(
      db.gasSwitches,
    )..where((t) => t.diveId.equals(diveId))).get();
    expect(switches, hasLength(2));
    expect(switches.every((s) => s.tankId == 'tank-a'), isTrue);
  });

  test('stores no switch for the gas the file says the dive starts on '
      '(#5582)', () async {
    final diveId = await seedDive(notes: '', buddy: '');
    await seedTank(diveId, id: 'tank-a', tankOrder: 0);
    await db
        .into(db.gasSwitches)
        .insert(
          GasSwitchesCompanion.insert(
            id: 'gs-old',
            diveId: diveId,
            tankId: 'tank-a',
            timestamp: 10,
            createdAt: 0,
          ),
        );

    await service.applyReimport(
      diveId: diveId,
      diveData: {
        'tanks': [
          {'order': 0, 'uddfTankId': '0:air', 'startPressure': 200.0},
        ],
        'gasSwitches': [
          {'timestamp': 10, 'tankRef': '0:air'},
        ],
      },
      now: DateTime(2026, 9, 3),
    );

    expect(
      await (db.select(
        db.gasSwitches,
      )..where((t) => t.diveId.equals(diveId))).get(),
      isEmpty,
    );
    // The dropped row was never published, so nothing is marked for it.
    final marks = await (db.select(
      db.syncRecords,
    )..where((t) => t.entityType.equals('gasSwitches'))).get();
    expect(marks.where((m) => m.recordId != 'gs-old'), isEmpty);
  });

  test('an edited switch list survives the resync (#32)', () async {
    final diveId = await seedDive(notes: '', buddy: '');
    await (db.update(db.dives)..where((t) => t.id.equals(diveId))).write(
      const DivesCompanion(gasSwitchesEdited: Value(true)),
    );
    await seedTank(diveId, id: 'tank-a', tankOrder: 0);
    await db
        .into(db.gasSwitches)
        .insert(
          GasSwitchesCompanion.insert(
            id: 'gs-old',
            diveId: diveId,
            tankId: 'tank-a',
            timestamp: 0,
            createdAt: 0,
          ),
        );

    await service.applyReimport(
      diveId: diveId,
      diveData: {
        'tanks': [
          {'order': 0, 'startPressure': 200.0},
        ],
        'gasSwitches': [
          {'timestamp': 0, 'tankIndex': 0},
          {'timestamp': 600, 'tankIndex': 0},
        ],
      },
      now: DateTime(2026, 9, 3),
    );

    final switches = await (db.select(
      db.gasSwitches,
    )..where((t) => t.diveId.equals(diveId))).get();
    expect(switches.map((s) => s.id), ['gs-old']);
    final tombstones = await (db.select(
      db.deletionLog,
    )..where((t) => t.entityType.equals('gasSwitches'))).get();
    expect(tombstones, isEmpty);
  });

  test(
    'preserves existing gas switches when diveData has no gasSwitches key',
    () async {
      final diveId = await seedDive(notes: '', buddy: '');
      await seedTank(diveId, id: 'tank-a', tankOrder: 0);
      await db
          .into(db.gasSwitches)
          .insert(
            GasSwitchesCompanion.insert(
              id: 'gs-old',
              diveId: diveId,
              tankId: 'tank-a',
              timestamp: 0,
              createdAt: 0,
            ),
          );

      await service.applyReimport(
        diveId: diveId,
        diveData: {
          'maxDepth': 18.0,
          'tanks': [
            {'order': 0, 'startPressure': 200.0},
          ],
        },
        now: DateTime(2026, 9, 3),
      );

      final switches = await (db.select(
        db.gasSwitches,
      )..where((t) => t.diveId.equals(diveId))).get();
      expect(switches, hasLength(1));
      expect(switches.single.id, 'gs-old');
    },
  );

  test('reports skipped for a dive with no rows', () async {
    final result = await service.applyReimport(
      diveId: 'does-not-exist',
      diveData: const {},
      now: DateTime(2026, 9, 3),
    );
    expect(result.updated, isFalse);
    expect(result.skippedReason, DiveResyncFailure.diveMissing);
  });

  test('refreshes the primary dive_data_sources snapshot', () async {
    final diveId = await seedDive(notes: '', buddy: '');
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion.insert(
            id: 'src-1',
            diveId: diveId,
            isPrimary: const Value(true),
            importedAt: DateTime.fromMillisecondsSinceEpoch(0),
            createdAt: DateTime.fromMillisecondsSinceEpoch(0),
            maxDepth: const Value(10.0),
          ),
        );

    await service.applyReimport(
      diveId: diveId,
      diveData: {'maxDepth': 25.0, 'avgDepth': 14.0},
      now: DateTime(2026, 9, 3),
    );

    final source = await (db.select(
      db.diveDataSources,
    )..where((t) => t.id.equals('src-1'))).getSingle();
    expect(source.maxDepth, 25.0);
    expect(source.avgDepth, 14.0);
  });

  test(
    'refreshes entryTime/exitTime/duration/cns/otu from the real parser shapes',
    () async {
      // entryTime/exitTime are DateTimes (only uddf_full_import_service.dart
      // ever emits entryTime, from DateTime.tryParse) and duration is always
      // a Duration (fit/macdive/subsurface/danDl7/ratioXml all emit one) --
      // never epoch-millis ints or raw seconds ints.
      final diveId = await seedDive(notes: '', buddy: '');
      await db
          .into(db.diveDataSources)
          .insert(
            DiveDataSourcesCompanion.insert(
              id: 'src-1',
              diveId: diveId,
              isPrimary: const Value(true),
              importedAt: DateTime.fromMillisecondsSinceEpoch(0),
              createdAt: DateTime.fromMillisecondsSinceEpoch(0),
            ),
          );

      await service.applyReimport(
        diveId: diveId,
        diveData: {
          'entryTime': DateTime(2026, 9, 1, 9),
          'exitTime': DateTime(2026, 9, 1, 9, 41),
          'duration': const Duration(minutes: 40),
          'cnsEnd': 12.5,
          'otu': 8.0,
        },
        now: DateTime(2026, 9, 3),
      );

      final source = await (db.select(
        db.diveDataSources,
      )..where((t) => t.id.equals('src-1'))).getSingle();
      expect(source.entryTime, DateTime(2026, 9, 1, 9));
      expect(source.exitTime, DateTime(2026, 9, 1, 9, 41));
      expect(source.duration, 40 * 60);
      expect(source.cns, 12.5);
      expect(source.otu, 8.0);
    },
  );

  test(
    'marks the dive, its tanks, and its primary source pending sync',
    () async {
      final diveId = await seedDive(notes: '', buddy: '');
      await seedTank(diveId, id: 'tank-a', tankOrder: 0);
      await db
          .into(db.diveDataSources)
          .insert(
            DiveDataSourcesCompanion.insert(
              id: 'src-1',
              diveId: diveId,
              isPrimary: const Value(true),
              importedAt: DateTime.fromMillisecondsSinceEpoch(0),
              createdAt: DateTime.fromMillisecondsSinceEpoch(0),
            ),
          );
      final syncRepository = SyncRepository(database: db);
      final serviceWithSync = DiveReimportService(
        db: db,
        syncRepository: syncRepository,
      );

      await serviceWithSync.applyReimport(
        diveId: diveId,
        diveData: {
          'maxDepth': 20.0,
          'tanks': [
            {'order': 0, 'startPressure': 200.0},
          ],
        },
        now: DateTime(2026, 9, 3),
      );

      final pending = await syncRepository.getPendingRecords();
      final pendingByType = <String, Set<String>>{};
      for (final record in pending) {
        pendingByType
            .putIfAbsent(record.entityType, () => {})
            .add(record.recordId);
      }
      expect(pendingByType['dives'], contains(diveId));
      expect(pendingByType['diveTanks'], contains('tank-a'));
      expect(pendingByType['diveDataSources'], contains('src-1'));
    },
  );

  Future<void> seedSource(
    String diveId, {
    required String id,
    bool isPrimary = true,
    String? computerId,
    Uint8List? rawData,
  }) async {
    await db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion.insert(
            id: id,
            diveId: diveId,
            isPrimary: Value(isPrimary),
            computerId: Value(computerId),
            rawData: Value(rawData),
            importedAt: DateTime.fromMillisecondsSinceEpoch(0),
            createdAt: DateTime.fromMillisecondsSinceEpoch(0),
          ),
        );
  }

  Future<void> seedComputer(String id) async {
    await db
        .into(db.diveComputers)
        .insert(
          DiveComputersCompanion.insert(
            id: id,
            name: 'Perdix',
            createdAt: 0,
            updatedAt: 0,
          ),
        );
  }

  const profileWithPressure = [
    {
      'timestamp': 0,
      'depth': 0.0,
      'allTankPressures': [
        {'tankIndex': 0, 'pressure': 200.0},
      ],
    },
    {
      'timestamp': 60,
      'depth': 20.0,
      'allTankPressures': [
        {'tankIndex': 0, 'pressure': 180.0},
      ],
    },
    {
      'timestamp': 1200,
      'depth': 20.0,
      'allTankPressures': [
        {'tankIndex': 0, 'pressure': 90.0},
      ],
    },
    {'timestamp': 1500, 'depth': 3.0},
  ];

  group('source ownership (#1164/#1177 guards)', () {
    test('a multi-source dive keeps every source strand untouched', () async {
      final diveId = await seedDive(notes: '', buddy: '');
      await seedComputer('computer-perdix');
      await seedSource(diveId, id: 'src-file');
      await seedSource(
        diveId,
        id: 'src-perdix',
        isPrimary: false,
        computerId: 'computer-perdix',
        rawData: Uint8List.fromList([1, 2, 3]),
      );
      await seedTank(diveId, id: 'tank-a', tankOrder: 0, startPressure: 200);
      await db
          .into(db.gasSwitches)
          .insert(
            GasSwitchesCompanion.insert(
              id: 'gs-perdix',
              diveId: diveId,
              tankId: 'tank-a',
              timestamp: 0,
              createdAt: 0,
            ),
          );
      await TankPressureRepository().insertTankPressures(diveId, {
        'tank-a': [(timestamp: 0, pressure: 200.0)],
      });
      await ProfileSeriesRepository(database: db).insertSeries(
        diveId: diveId,
        computerId: 'computer-perdix',
        sourceId: 'src-perdix',
        samples: const [
          codec.ProfileSample(timestamp: 0, depth: 0.0),
          codec.ProfileSample(timestamp: 60, depth: 30.0),
        ],
      );

      await service.applyReimport(
        diveId: diveId,
        diveData: {
          'maxDepth': 18.0,
          'tanks': [
            {'order': 0, 'startPressure': 200.0},
          ],
          'gasSwitches': [
            {'timestamp': 900, 'tankIndex': 0},
          ],
          'profile': profileWithPressure,
        },
        now: DateTime(2026, 9, 3),
      );

      final switches = await (db.select(
        db.gasSwitches,
      )..where((t) => t.diveId.equals(diveId))).get();
      expect(switches.map((row) => row.id), [
        'gs-perdix',
      ], reason: 'the other source authored these; resync must not touch them');

      final pressures = await (db.select(
        db.tankPressureSeries,
      )..where((t) => t.diveId.equals(diveId))).get();
      expect(pressures, hasLength(1));

      final series = await (db.select(
        db.diveProfileSeries,
      )..where((t) => t.diveId.equals(diveId))).get();
      expect(series.map((row) => row.sourceId), [
        'src-perdix',
      ], reason: 'the consolidated strand must survive a resync intact');
    });

    test('a multi-source dive reports its profile as preserved', () async {
      // The write is real -- the primary source still owns the dive header --
      // but the profile, switches and pressures are deliberately untouched,
      // so "Dive updated from the original file" would be a lie. Same signal
      // ReparseService surfaces as profilesPreserved (#1164).
      final diveId = await seedDive(notes: '', buddy: '');
      await seedSource(diveId, id: 'src-file');
      await seedSource(diveId, id: 'src-perdix', isPrimary: false);

      final result = await service.applyReimport(
        diveId: diveId,
        diveData: {'maxDepth': 18.0, 'profile': profileWithPressure},
        now: DateTime(2026, 9, 3),
      );

      expect(result.updated, isTrue);
      expect(result.profilePreserved, isTrue);
    });

    test('a single-source dive reports nothing preserved', () async {
      final diveId = await seedDive(notes: '', buddy: '');
      await seedSource(diveId, id: 'src-file');

      final result = await service.applyReimport(
        diveId: diveId,
        diveData: {'maxDepth': 18.0, 'profile': profileWithPressure},
        now: DateTime(2026, 9, 3),
      );

      expect(result.profilePreserved, isFalse);
    });

    test('a combined dive (no primary source row) keeps its dive header '
        'too', () async {
      // No row claims to have authored this dive's summary, so nothing in the
      // fresh parse is entitled to overwrite it -- the same rule
      // ReparseService applies by writing the dive row only for the primary
      // source.
      final diveId = await seedDive(notes: '', buddy: '');
      await (db.update(db.dives)..where((t) => t.id.equals(diveId))).write(
        const DivesCompanion(maxDepth: Value(31.0)),
      );
      await seedSource(diveId, id: 'src-a', isPrimary: false);
      await seedSource(diveId, id: 'src-b', isPrimary: false);

      final result = await service.applyReimport(
        diveId: diveId,
        diveData: {'maxDepth': 18.0},
        now: DateTime(2026, 9, 3),
      );

      final dive = await (db.select(
        db.dives,
      )..where((t) => t.id.equals(diveId))).getSingle();
      expect(dive.maxDepth, 31.0);
      expect(result.profilePreserved, isTrue);
    });

    test('a combined dive (no primary source row) is left alone', () async {
      final diveId = await seedDive(notes: '', buddy: '');
      await seedSource(diveId, id: 'src-a', isPrimary: false);
      await seedSource(diveId, id: 'src-b', isPrimary: false);
      await ProfileSeriesRepository(database: db).insertSeries(
        diveId: diveId,
        samples: const [
          codec.ProfileSample(timestamp: 0, depth: 0.0),
          codec.ProfileSample(timestamp: 60, depth: 30.0),
        ],
      );

      await service.applyReimport(
        diveId: diveId,
        diveData: {'maxDepth': 18.0, 'profile': profileWithPressure},
        now: DateTime(2026, 9, 3),
      );

      final series = await (db.select(
        db.diveProfileSeries,
      )..where((t) => t.diveId.equals(diveId))).get();
      expect(series, hasLength(1));
      expect(series.single.sampleCount, 2);
    });

    test('a single-source dive gets its profile replaced, attributed to '
        'the source it came from', () async {
      final diveId = await seedDive(notes: '', buddy: '');
      await seedComputer('computer-perdix');
      await seedSource(diveId, id: 'src-file', computerId: 'computer-perdix');
      await seedTank(diveId, id: 'tank-a', tankOrder: 0);
      await ProfileSeriesRepository(database: db).insertSeries(
        diveId: diveId,
        samples: const [codec.ProfileSample(timestamp: 0, depth: 0.0)],
      );

      await service.applyReimport(
        diveId: diveId,
        diveData: {
          'maxDepth': 20.0,
          'tanks': [
            {'order': 0, 'startPressure': 200.0},
          ],
          'profile': profileWithPressure,
        },
        now: DateTime(2026, 9, 3),
      );

      final series = await (db.select(
        db.diveProfileSeries,
      )..where((t) => t.diveId.equals(diveId))).get();
      expect(series, hasLength(1));
      expect(series.single.sampleCount, 4);
      expect(series.single.sourceId, 'src-file');
      expect(
        series.single.computerId,
        isNull,
        reason:
            'a file import writes its samples with no computer; stamping one '
            'joins the delete scope of that computer',
      );
    });

    test('a replaced profile keeps the Avelo samples (#4664)', () async {
      final diveId = await seedDive(notes: '', buddy: '');
      await seedComputer('computer-perdix');
      await seedSource(diveId, id: 'src-file', computerId: 'computer-perdix');
      await ProfileSeriesRepository(database: db).insertSeries(
        diveId: diveId,
        samples: const [codec.ProfileSample(timestamp: 0, depth: 0.0)],
      );

      await service.applyReimport(
        diveId: diveId,
        diveData: {
          'maxDepth': 9.0,
          'profile': [
            {
              'timestamp': 0,
              'depth': 3.0,
              'aveloBuoyancy': -0.393,
              'aveloGasRemaining': 100,
              'computerRmv': 10.68,
              'trim': -13.0,
            },
            {'timestamp': 60, 'depth': 9.0},
          ],
        },
        now: DateTime(2026, 9, 3),
      );

      final samples = (await ProfileSeriesRepository(
        database: db,
      ).getSeriesForDive(diveId)).single.samples;
      expect(samples[0].aveloBuoyancy, -0.393);
      expect(samples[0].aveloGasRemaining, 100);
      expect(samples[0].computerRmv, 10.68);
      expect(samples[0].trim, -13.0);
      expect(samples[1].aveloGasRemaining, isNull);
      expect(samples[1].trim, isNull);
    });

    test('a profile the diver hand-edited survives the resync', () async {
      // saveEditedProfile writes the correction as a primary, null-computer
      // series owned by the primary source and demotes the parsed strand it
      // corrects. On a single-source dive the resync owns everything, so a
      // dive-wide profile delete takes the correction with it and tombstones
      // it to every peer -- the exact harm #478 exists to remove.
      final diveId = await seedDive(notes: '', buddy: '');
      await seedSource(diveId, id: 'src-file');
      await ProfileSeriesRepository(database: db).insertSeries(
        diveId: diveId,
        samples: const [
          codec.ProfileSample(timestamp: 0, depth: 0.0),
          codec.ProfileSample(timestamp: 60, depth: 18.0),
        ],
      );
      await DiveRepository().saveEditedProfile(diveId, const [
        domain.DiveProfilePoint(timestamp: 0, depth: 0.0),
        domain.DiveProfilePoint(timestamp: 60, depth: 17.0),
        domain.DiveProfilePoint(timestamp: 120, depth: 16.0),
      ]);
      final editId = (await (db.select(
        db.diveProfileSeries,
      )..where((t) => t.isPrimary.equals(true))).getSingle()).id;

      await service.applyReimport(
        diveId: diveId,
        diveData: {'maxDepth': 20.0, 'profile': profileWithPressure},
        now: DateTime(2026, 9, 3),
      );

      final series = await (db.select(
        db.diveProfileSeries,
      )..where((t) => t.diveId.equals(diveId))).get();
      final edit = series.where((row) => row.id == editId);
      expect(
        edit,
        hasLength(1),
        reason: 'the hand-edited series is not the parser to delete',
      );
      expect(edit.single.isPrimary, isTrue);
      expect(edit.single.sampleCount, 3);

      final fresh = series.where((row) => row.id != editId);
      expect(
        fresh.map((row) => row.sampleCount),
        [profileWithPressure.length],
        reason:
            'the fresh parse still lands, demoted under the correction the '
            'diver made',
      );
      expect(fresh.single.isPrimary, isFalse);
    });

    test('the resynced strand survives a re-parse of the computer the '
        'file import was matched to', () async {
      // matchImportedComputer matches a file import to an already-registered
      // downloaded computer on serial alone, so a file source row routinely
      // carries a physical computer's id while its rawData stays null --
      // invisible to sourceOwnsProfileStrand's contention check. If resync
      // stamped that computer on the profile, the file strand would sit on
      // the computer's own strand, which a delete by computer takes whole
      // (#478).
      final diveId = await seedDive(notes: '', buddy: '');
      await seedComputer('computer-perdix');
      await seedSource(diveId, id: 'src-file', computerId: 'computer-perdix');
      await ProfileSeriesRepository(database: db).insertSeries(
        diveId: diveId,
        samples: const [codec.ProfileSample(timestamp: 0, depth: 0.0)],
      );

      await service.applyReimport(
        diveId: diveId,
        diveData: {'maxDepth': 20.0, 'profile': profileWithPressure},
        now: DateTime(2026, 9, 3),
      );

      await ProfileSeriesRepository(
        database: db,
      ).deleteByComputer(diveId, 'computer-perdix');

      final series = await (db.select(
        db.diveProfileSeries,
      )..where((t) => t.diveId.equals(diveId))).get();
      expect(series, hasLength(1));
      expect(series.single.sampleCount, 4);
    });
  });

  test('keeps the pressure series of a tank the fresh parse never '
      'mentions', () async {
    // The unmatched tank is deliberately kept (dive_tanks has no provenance,
    // and the #276 cascade makes a wrong delete unrecoverable), so its
    // pressures have to be kept with it: a dive-wide delete leaves the diver
    // a stage cylinder with its history tombstoned away.
    final diveId = await seedDive(notes: '', buddy: '');
    await seedSource(diveId, id: 'src-file');
    await seedTank(diveId, id: 'tank-a', tankOrder: 0);
    await seedTank(diveId, id: 'diver-stage', tankOrder: 1);
    await TankPressureRepository().insertTankPressures(diveId, {
      'tank-a': [(timestamp: 0, pressure: 190.0)],
      'diver-stage': [(timestamp: 900, pressure: 180.0)],
    });

    await service.applyReimport(
      diveId: diveId,
      diveData: {
        'tanks': [
          {'order': 0, 'startPressure': 200.0},
        ],
        'profile': profileWithPressure,
      },
      now: DateTime(2026, 9, 3),
    );

    final stage = await TankPressureRepository().getPressuresForTank(
      diveId,
      'diver-stage',
    );
    expect(stage.map((p) => p.timestamp), [900]);
    expect(stage.single.pressure, 180.0);

    final replaced = await TankPressureRepository().getPressuresForTank(
      diveId,
      'tank-a',
    );
    expect(replaced.map((p) => p.timestamp), [
      0,
      60,
      1200,
    ], reason: 'a tank the fresh parse does cover is still replaced whole');
    expect(replaced.first.pressure, 200.0);
  });

  test('a profile with no pressure samples leaves pressure history '
      'alone', () async {
    final diveId = await seedDive(notes: '', buddy: '');
    await seedSource(diveId, id: 'src-file');
    await seedTank(diveId, id: 'tank-a', tankOrder: 0);
    await TankPressureRepository().insertTankPressures(diveId, {
      'tank-a': [(timestamp: 600, pressure: 120.0)],
    });

    await service.applyReimport(
      diveId: diveId,
      diveData: {
        'tanks': [
          {'order': 0, 'startPressure': 200.0},
        ],
        'profile': const [
          {'timestamp': 0, 'depth': 0.0},
          {'timestamp': 60, 'depth': 20.0},
          {'timestamp': 1200, 'depth': 20.0},
        ],
      },
      now: DateTime(2026, 9, 3),
    );

    final series = await (db.select(
      db.tankPressureSeries,
    )..where((t) => t.tankId.equals('tank-a'))).get();
    expect(series, isNotEmpty);
  });

  test('recomputes bottomTime from the replaced profile', () async {
    final diveId = await seedDive(notes: '', buddy: '');
    await seedSource(diveId, id: 'src-file');
    await (db.update(db.dives)..where((t) => t.id.equals(diveId))).write(
      const DivesCompanion(bottomTime: Value(99)),
    );

    await service.applyReimport(
      diveId: diveId,
      diveData: {'maxDepth': 20.0, 'profile': profileWithPressure},
      now: DateTime(2026, 9, 3),
    );

    final dive = await (db.select(
      db.dives,
    )..where((t) => t.id.equals(diveId))).getSingle();
    expect(dive.bottomTime, 1200);
  });

  test('keeps a bottom time the parse states over the profile', () async {
    // Submersion's own UDDF states the bottom time (issue #4181), as the
    // first import keeps it: even equal to the runtime, it is no echo.
    final diveId = await seedDive(notes: '', buddy: '');
    await seedSource(diveId, id: 'src-file');

    await service.applyReimport(
      diveId: diveId,
      diveData: {
        'maxDepth': 20.0,
        'profile': profileWithPressure,
        'runtime': const Duration(minutes: 41),
        'bottomTime': const Duration(minutes: 41),
      },
      now: DateTime(2026, 9, 3),
    );

    final dive = await (db.select(
      db.dives,
    )..where((t) => t.id.equals(diveId))).getSingle();
    expect(dive.bottomTime, 41 * 60);
    expect(dive.runtime, 41 * 60);
  });

  group('fresh-parse tank identity (the keys real parsers emit)', () {
    test('resolves gas switches by tankRef, the key subsurface and DAN DL7 '
        'emit', () async {
      // subsurface_xml_parser and dan_dl7_import_parser never put `tankIndex`
      // on a gas switch: the switch carries `tankRef` and the tank it names
      // carries the matching `uddfTankId`, which is what the import path
      // resolves against.
      final diveId = await seedDive(notes: '', buddy: '');
      await seedTank(diveId, id: 'tank-a', tankOrder: 0);
      await seedTank(diveId, id: 'tank-b', tankOrder: 1);

      await service.applyReimport(
        diveId: diveId,
        diveData: {
          'tanks': [
            {'order': 0, 'uddfTankId': '0:back gas', 'startPressure': 200.0},
            {'order': 1, 'uddfTankId': '1:deco', 'startPressure': 207.0},
          ],
          'gasSwitches': [
            {'timestamp': 300, 'tankRef': '0:back gas'},
            {'timestamp': 1200, 'tankRef': '1:deco'},
          ],
        },
        now: DateTime(2026, 9, 3),
      );

      final switches =
          await (db.select(db.gasSwitches)
                ..where((t) => t.diveId.equals(diveId))
                ..orderBy([(t) => OrderingTerm.asc(t.timestamp)]))
              .get();
      expect(switches.map((s) => s.tankId), ['tank-a', 'tank-b']);
    });

    test('resolves gas switches by gasMixRef, the key UDDF <switchmix> '
        'emits', () async {
      // MacDive-style UDDF marks a gas change with <switchmix ref>, so the
      // switch names a gas mix UUID and the tank carries `uddfGasMixRef`.
      final diveId = await seedDive(notes: '', buddy: '');
      await seedTank(diveId, id: 'tank-a', tankOrder: 0);
      await seedTank(diveId, id: 'tank-b', tankOrder: 1);

      await service.applyReimport(
        diveId: diveId,
        diveData: {
          'tanks': [
            {'order': 0, 'uddfGasMixRef': 'mix-air', 'startPressure': 200.0},
            {'order': 1, 'uddfGasMixRef': 'mix-ean50', 'startPressure': 207.0},
          ],
          'gasSwitches': [
            {'timestamp': 300, 'gasMixRef': 'mix-air'},
            {'timestamp': 1200, 'gasMixRef': 'mix-ean50'},
          ],
        },
        now: DateTime(2026, 9, 3),
      );

      final switches =
          await (db.select(db.gasSwitches)
                ..where((t) => t.diveId.equals(diveId))
                ..orderBy([(t) => OrderingTerm.asc(t.timestamp)]))
              .get();
      expect(switches.map((s) => s.tankId), ['tank-a', 'tank-b']);
    });

    test('reads allTankPressures positionally, not by the parsed tank '
        'order', () async {
      // A UDDF re-import carries <tankorder> verbatim, so `order` is whatever
      // dive_tanks held (1 and 2 here, after the diver removed the original
      // first cylinder), while allTankPressures' `tankIndex` is an index into
      // the tanks list -- uddf_full_import_service builds it from
      // `tankRefToIndex[uddfTankId] = i`.
      final diveId = await seedDive(notes: '', buddy: '');
      await seedTank(diveId, id: 'tank-a', tankOrder: 1);
      await seedTank(diveId, id: 'tank-b', tankOrder: 2);

      await service.applyReimport(
        diveId: diveId,
        diveData: {
          'tanks': [
            {'order': 1, 'startPressure': 200.0},
            {'order': 2, 'startPressure': 207.0},
          ],
          'profile': const [
            {
              'timestamp': 0,
              'depth': 0.0,
              'allTankPressures': [
                {'tankIndex': 0, 'pressure': 200.0},
                {'tankIndex': 1, 'pressure': 207.0},
              ],
            },
            {
              'timestamp': 600,
              'depth': 20.0,
              'allTankPressures': [
                {'tankIndex': 0, 'pressure': 150.0},
                {'tankIndex': 1, 'pressure': 207.0},
              ],
            },
          ],
        },
        now: DateTime(2026, 9, 3),
      );

      final back = await TankPressureRepository().getPressuresForTank(
        diveId,
        'tank-a',
      );
      expect(back.map((p) => p.pressure), [200.0, 150.0]);
      final deco = await TankPressureRepository().getPressuresForTank(
        diveId,
        'tank-b',
      );
      expect(deco.map((p) => p.pressure), [207.0, 207.0]);
    });

    test(
      'takes a backup\'s exact pressure series over its waypoints',
      () async {
        // The waypoints are a projection onto the depth clock: resyncing the
        // file a restore kept must not trade the series it restored for them
        // (issue #3917).
        final diveId = await seedDive(notes: '', buddy: '');
        await seedTank(diveId, id: 'tank-a', tankOrder: 0);
        await seedTank(diveId, id: 'tank-b', tankOrder: 1);
        await TankPressureRepository().insertTankPressures(diveId, {
          'tank-a': [(timestamp: 9, pressure: 195.0)],
          'tank-b': [(timestamp: 0, pressure: 207.0)],
        });

        await service.applyReimport(
          diveId: diveId,
          diveData: {
            'tanks': [
              {'order': 0, 'uddfTankId': 'tank_a'},
              {'order': 1, 'uddfTankId': 'tank_b'},
            ],
            'profile': const [
              {
                'timestamp': 10,
                'depth': 12.0,
                'allTankPressures': [
                  {'tankIndex': 0, 'pressure': 195.0},
                ],
              },
            ],
            UddfSourceAttribution.seriesKey: <Map<String, dynamic>>[
              {
                'tankRef': 'tank_a',
                'sourceOrdinal': null,
                'computerOrdinal': null,
                'samples': const <({int timestamp, double pressure})>[
                  (timestamp: 9, pressure: 195.0),
                  (timestamp: 21, pressure: 185.0),
                ],
              },
            ],
          },
          now: DateTime(2026, 9, 3),
        );

        final back = await TankPressureRepository().getPressuresForTank(
          diveId,
          'tank-a',
        );
        expect(back.map((p) => (p.timestamp, p.pressure)), [
          (9, 195.0),
          (21, 185.0),
        ]);
        // A tank the block does not name keeps its history.
        final deco = await TankPressureRepository().getPressuresForTank(
          diveId,
          'tank-b',
        );
        expect(deco.map((p) => p.pressure), [207.0]);
      },
    );

    test(
      'keeps each stretch of a backup\'s series a series of its own',
      () async {
        // Joined, the two would span the gap between them and hide a recording
        // another source made there (issue #2492).
        final diveId = await seedDive(notes: '', buddy: '');
        await seedTank(diveId, id: 'tank-a', tankOrder: 0);

        await service.applyReimport(
          diveId: diveId,
          diveData: {
            'tanks': [
              {'order': 0, 'uddfTankId': 'tank_a'},
            ],
            UddfSourceAttribution.seriesKey: <Map<String, dynamic>>[
              for (final start in const [0, 100])
                {
                  'tankRef': 'tank_a',
                  'sourceOrdinal': null,
                  'computerOrdinal': null,
                  'samples': <({int timestamp, double pressure})>[
                    (timestamp: start, pressure: 200.0),
                    (timestamp: start + 10, pressure: 190.0),
                  ],
                },
            ],
          },
          now: DateTime(2026, 9, 3),
        );

        final rows = await db.select(db.tankPressureSeries).get();
        expect(rows.where((row) => row.diveId == diveId), hasLength(2));
      },
    );

    test('carries over one existing row per parsed tank when the parser '
        'omits order', () async {
      // ShearwaterDiveMapper.mapTanks emits no `order` key at all, so the
      // import wrote every row with tank_order 0 and the fresh parse has
      // nothing but list position to identify a tank by.
      final diveId = await seedDive(notes: '', buddy: '');
      await seedTank(diveId, id: 'tank-a', tankOrder: 0);
      await seedTank(diveId, id: 'tank-b', tankOrder: 0);

      await service.applyReimport(
        diveId: diveId,
        diveData: {
          'tanks': [
            {'gasMix': const domain.GasMix(o2: 32.0), 'startPressure': 200.0},
            {'gasMix': const domain.GasMix(o2: 50.0), 'startPressure': 207.0},
          ],
        },
        now: DateTime(2026, 9, 3),
      );

      final tanks = await (db.select(
        db.diveTanks,
      )..where((t) => t.diveId.equals(diveId))).get();
      expect(
        tanks.map((t) => t.id),
        unorderedEquals(['tank-a', 'tank-b']),
        reason: 'no third row invented, no row dropped',
      );
      final byId = {for (final t in tanks) t.id: t};
      expect(byId['tank-a']!.o2Percent, 32.0);
      expect(byId['tank-a']!.startPressure, 200.0);
      expect(byId['tank-b']!.o2Percent, 50.0);
      expect(byId['tank-b']!.startPressure, 207.0);
    });
  });

  group('dive row mirrors a computer re-parse', () {
    test('rewrites runtime, the clock and exitTime from the fresh '
        'parse', () async {
      // A parser fix that changes the recording length has to move the header,
      // the list and every surface-interval calculation with it: ReparseService
      // writes runtime/diveDateTime/entryTime/exitTime unconditionally.
      final diveId = await seedDive(notes: '', buddy: '');
      await seedSource(diveId, id: 'src-file');
      await (db.update(db.dives)..where((t) => t.id.equals(diveId))).write(
        const DivesCompanion(runtime: Value(2100), exitTime: Value(3100)),
      );

      final dateTime = DateTime(2026, 9, 1, 9);
      await service.applyReimport(
        diveId: diveId,
        diveData: {
          'dateTime': dateTime,
          'runtime': const Duration(minutes: 50),
          'maxDepth': 20.0,
        },
        now: DateTime(2026, 9, 3),
      );

      final dive = await (db.select(
        db.dives,
      )..where((t) => t.id.equals(diveId))).getSingle();
      expect(dive.runtime, 50 * 60);
      expect(dive.diveDateTime, dateTime.millisecondsSinceEpoch);
      expect(dive.entryTime, dateTime.millisecondsSinceEpoch);
      expect(
        dive.exitTime,
        dateTime.add(const Duration(minutes: 50)).millisecondsSinceEpoch,
      );
    });

    test('leaves bottom time empty when only a runtime is given, as the '
        'importer does', () async {
      // The runtime counts the ascent and stops, which bottom time leaves
      // out, so neither path takes one for the other (issue #5184).
      final diveId = await seedDive(notes: '', buddy: '');
      await seedSource(diveId, id: 'src-file');

      await service.applyReimport(
        diveId: diveId,
        diveData: {
          'dateTime': DateTime(2026, 9, 1, 9),
          'runtime': const Duration(minutes: 50),
        },
        now: DateTime(2026, 9, 3),
      );

      final dive = await (db.select(
        db.dives,
      )..where((t) => t.id.equals(diveId))).getSingle();
      expect(dive.bottomTime, isNull);
    });

    test('leaves the dive mode alone when the parse states none', () async {
      // UDDF, FIT and MacDive state no mode. Defaulting those to open circuit
      // would not be writing what the parse says, it would be inventing a
      // value -- a computer re-parse always has a real parsed mode.
      final diveId = await seedDive(notes: '', buddy: '');
      await seedSource(diveId, id: 'src-file');
      await (db.update(db.dives)..where((t) => t.id.equals(diveId))).write(
        const DivesCompanion(diveMode: Value('ccr')),
      );

      await service.applyReimport(
        diveId: diveId,
        diveData: {'dateTime': DateTime(2026, 9, 1, 9), 'maxDepth': 20.0},
        now: DateTime(2026, 9, 3),
      );

      final dive = await (db.select(
        db.dives,
      )..where((t) => t.id.equals(diveId))).getSingle();
      expect(dive.diveMode, 'ccr');
    });

    test('keeps the summary values a file does not report', () async {
      // The same rule a computer re-parse applies (#5527): the dive's end CNS,
      // OTU and deco settings may have come from a download, a promoted source
      // or a plan, so a file silent on them is no reason to drop them. The
      // source row still records the file's own answer.
      final diveId = await seedDive(notes: '', buddy: '');
      await seedSource(diveId, id: 'src-file');
      await (db.update(db.dives)..where((t) => t.id.equals(diveId))).write(
        const DivesCompanion(
          decoAlgorithm: Value('buhlmann'),
          gradientFactorLow: Value(30),
          gradientFactorHigh: Value(70),
          decoConservatism: Value(2),
          cnsEnd: Value(44.0),
          otu: Value(30.0),
        ),
      );

      await service.applyReimport(
        diveId: diveId,
        diveData: {'dateTime': DateTime(2026, 9, 1, 9), 'maxDepth': 20.0},
        now: DateTime(2026, 9, 3),
      );

      final dive = await (db.select(
        db.dives,
      )..where((t) => t.id.equals(diveId))).getSingle();
      expect(dive.decoAlgorithm, 'buhlmann');
      expect(dive.gradientFactorLow, 30);
      expect(dive.gradientFactorHigh, 70);
      expect(dive.decoConservatism, 2);
      expect(dive.cnsEnd, 44.0);
      expect(dive.otu, 30.0);
    });

    test('writes the O2 exposure the file parse carries', () async {
      // ParsedDive has no OTU, so a computer re-parse leaves that column
      // alone; a file parse does carry one, and the synthesised source row has
      // stored it since the first import.
      final diveId = await seedDive(notes: '', buddy: '');
      await seedSource(diveId, id: 'src-file');

      await service.applyReimport(
        diveId: diveId,
        diveData: {
          'dateTime': DateTime(2026, 9, 1, 9),
          'cnsStart': 3.0,
          'cnsEnd': 18.0,
          'otu': 12.0,
          'decoConservatism': 1,
        },
        now: DateTime(2026, 9, 3),
      );

      final dive = await (db.select(
        db.dives,
      )..where((t) => t.id.equals(diveId))).getSingle();
      expect(dive.cnsStart, 3.0);
      expect(dive.cnsEnd, 18.0);
      expect(dive.otu, 12.0);
      expect(dive.decoConservatism, 1);
    });

    test('a parse without a start CNS leaves the stored one (issue '
        '#5528)', () async {
      final diveId = await seedDive(notes: '', buddy: '');
      await seedSource(diveId, id: 'src-file');
      await (db.update(db.dives)..where((t) => t.id.equals(diveId))).write(
        const DivesCompanion(cnsStart: Value(7.0)),
      );

      await service.applyReimport(
        diveId: diveId,
        diveData: {'dateTime': DateTime(2026, 9, 1, 9)},
        now: DateTime(2026, 9, 3),
      );

      final dive = await (db.select(
        db.dives,
      )..where((t) => t.id.equals(diveId))).getSingle();
      // From a download, a cloud sync or the first import: a file silent on
      // it is no reason to drop it to 0.
      expect(dive.cnsStart, 7.0);
    });

    test('writes the computer tissue snapshot the file parse carries, and '
        'keeps it when the file reports none', () async {
      const tissue = ComputerTissueSnapshot(
        start: ComputerTissueState(n2LoadPercent: 0),
        end: ComputerTissueState(n2LoadPercent: 86),
      );
      final diveId = await seedDive(notes: '', buddy: '');
      await seedSource(diveId, id: 'src-file');

      Future<String?> stored() async => (await (db.select(
        db.dives,
      )..where((t) => t.id.equals(diveId))).getSingle()).computerTissueJson;

      await service.applyReimport(
        diveId: diveId,
        diveData: {
          'dateTime': DateTime(2026, 9, 1, 9),
          'computerTissue': tissue,
        },
        now: DateTime(2026, 9, 3),
      );
      expect(ComputerTissueSnapshot.decode(await stored()), tissue);

      // Like the end CNS beside it, the snapshot may have come from another
      // source, so a file silent on it leaves it.
      await service.applyReimport(
        diveId: diveId,
        diveData: {'dateTime': DateTime(2026, 9, 1, 9)},
        now: DateTime(2026, 9, 4),
      );
      expect(ComputerTissueSnapshot.decode(await stored()), tissue);
    });

    test('rewrites the dive mode the parse reports', () async {
      final diveId = await seedDive(notes: '', buddy: '');
      await seedSource(diveId, id: 'src-file');

      await service.applyReimport(
        diveId: diveId,
        diveData: {
          'dateTime': DateTime(2026, 9, 1, 9),
          'diveMode': DiveMode.ccr,
        },
        now: DateTime(2026, 9, 3),
      );

      final dive = await (db.select(
        db.dives,
      )..where((t) => t.id.equals(diveId))).getSingle();
      expect(dive.diveMode, 'ccr');
    });

    test('keeps water temp and GPS the parse does not report', () async {
      // The two exceptions a computer re-parse makes: another source or the
      // diver may have stamped these, and the source row still records that
      // this parse had nothing to say about them.
      final diveId = await seedDive(notes: '', buddy: '');
      await seedSource(diveId, id: 'src-file');
      await (db.update(db.dives)..where((t) => t.id.equals(diveId))).write(
        const DivesCompanion(
          waterTemp: Value(18.0),
          entryLatitude: Value(36.5),
          entryLongitude: Value(-5.1),
        ),
      );

      await service.applyReimport(
        diveId: diveId,
        diveData: {'dateTime': DateTime(2026, 9, 1, 9), 'maxDepth': 20.0},
        now: DateTime(2026, 9, 3),
      );

      final dive = await (db.select(
        db.dives,
      )..where((t) => t.id.equals(diveId))).getSingle();
      expect(dive.waterTemp, 18.0);
      expect(dive.entryLatitude, 36.5);
      expect(dive.entryLongitude, -5.1);
    });

    test('takes the GPS fix the fresh parse does report', () async {
      final diveId = await seedDive(notes: '', buddy: '');
      await seedSource(diveId, id: 'src-file');

      await service.applyReimport(
        diveId: diveId,
        diveData: {
          'dateTime': DateTime(2026, 9, 1, 9),
          'latitude': 36.7,
          'longitude': -5.3,
          'exitLatitude': 36.8,
          'exitLongitude': -5.4,
        },
        now: DateTime(2026, 9, 3),
      );

      final dive = await (db.select(
        db.dives,
      )..where((t) => t.id.equals(diveId))).getSingle();
      expect(dive.entryLatitude, 36.7);
      expect(dive.entryLongitude, -5.3);
      expect(dive.exitLatitude, 36.8);
      expect(dive.exitLongitude, -5.4);
    });

    test('stores a zero average depth as no average depth', () async {
      final diveId = await seedDive(notes: '', buddy: '');
      await seedSource(diveId, id: 'src-file');

      await service.applyReimport(
        diveId: diveId,
        diveData: {'dateTime': DateTime(2026, 9, 1, 9), 'avgDepth': 0.0},
        now: DateTime(2026, 9, 3),
      );

      final dive = await (db.select(
        db.dives,
      )..where((t) => t.id.equals(diveId))).getSingle();
      expect(dive.avgDepth, isNull);
    });
  });

  group('profile events mirror a computer re-parse', () {
    Future<void> seedEvent(String diveId, {required String id}) async {
      await db
          .into(db.diveProfileEvents)
          .insert(
            DiveProfileEventsCompanion.insert(
              id: id,
              diveId: diveId,
              timestamp: 60,
              eventType: 'bookmark',
              createdAt: 0,
            ),
          );
    }

    const freshEvents = [
      {'eventType': 'decoStopStart', 'timestamp': 900},
      {'eventType': 'ppO2High', 'timestamp': 1000, 'value': 1.7},
      {'eventType': 'bookmark', 'timestamp': 30, 'description': 'nice spot'},
    ];

    test('replaces the events of a dive it owns', () async {
      final diveId = await seedDive(notes: '', buddy: '');
      await seedSource(diveId, id: 'src-file');
      await seedEvent(diveId, id: 'ev-old');

      await service.applyReimport(
        diveId: diveId,
        diveData: {'dateTime': DateTime(2026, 9, 1, 9), 'events': freshEvents},
        now: DateTime(2026, 9, 3),
      );

      final events = await (db.select(
        db.diveProfileEvents,
      )..where((t) => t.diveId.equals(diveId))).get();
      expect(events.map((e) => e.id), isNot(contains('ev-old')));
      expect(events.map((e) => e.eventType), <String>{
        'decoStopStart',
        'ppO2High',
        'bookmark',
      });
      final ppO2 = events.firstWhere((e) => e.eventType == 'ppO2High');
      expect(ppO2.value, 1.7);
      expect(ppO2.severity, 'warning');
      final bookmark = events.firstWhere((e) => e.eventType == 'bookmark');
      expect(bookmark.description, 'nice spot');
      expect(
        bookmark.source,
        'imported',
        reason: 'the importer overrides the user-authored factory default',
      );
    });

    test('replaces the events a UDDF parse puts under profileEvents', () async {
      // SSRF and DL7 fill `events`, the UDDF path fills `profileEvents`. The
      // importer reads both; reading only the first here left the commonest
      // resync never replacing an event at all.
      final diveId = await seedDive(notes: '', buddy: '');
      await seedSource(diveId, id: 'src-file');
      await seedEvent(diveId, id: 'ev-old');

      await service.applyReimport(
        diveId: diveId,
        diveData: {
          'dateTime': DateTime(2026, 9, 1, 9),
          'profileEvents': freshEvents,
        },
        now: DateTime(2026, 9, 3),
      );

      final events = await (db.select(
        db.diveProfileEvents,
      )..where((e) => e.diveId.equals(diveId))).get();
      expect(events.map((e) => e.id), isNot(contains('ev-old')));
      expect(events.map((e) => e.eventType), <String>{
        'decoStopStart',
        'ppO2High',
        'bookmark',
      });
    });

    test('keeps the computer a backup names an event by: the <source> '
        'ordinal of the dive it owns', () async {
      // A full backup names an event's computer by its <source> ordinal, and
      // the restore resolves it; a resync of that backup reads the same
      // ordinal, which on the one-source dive it rewrites is that source.
      final diveId = await seedDive(notes: '', buddy: '');
      await seedComputer('comp-1');
      await seedSource(diveId, id: 'src-1', computerId: 'comp-1');

      await service.applyReimport(
        diveId: diveId,
        diveData: {
          'dateTime': DateTime(2026, 9, 1, 9),
          'profileEvents': [
            {
              'eventType': 'ppO2High',
              'timestamp': 60,
              'value': 1.7,
              'computerOrdinal': 0,
            },
            {'eventType': 'decoStopStart', 'timestamp': 120},
          ],
        },
        now: DateTime(2026, 9, 3),
      );

      final events = await (db.select(
        db.diveProfileEvents,
      )..where((t) => t.diveId.equals(diveId))).get();
      expect(
        events.singleWhere((e) => e.eventType == 'ppO2High').computerId,
        'comp-1',
      );
      expect(
        events.singleWhere((e) => e.eventType == 'decoStopStart').computerId,
        isNull,
      );
    });

    test('keeps a user-authored annotation without re-stamping it', () async {
      // No scope reaches a user event on a peer inside the compatibility
      // floor, and a fresh stamp would let this copy beat a peer's move.
      final diveId = await seedDive(notes: '', buddy: '');
      await seedSource(diveId, id: 'src-file');
      await seedEvent(diveId, id: 'ev-old');
      await db
          .into(db.diveProfileEvents)
          .insert(
            DiveProfileEventsCompanion.insert(
              id: 'ann-1',
              diveId: diveId,
              timestamp: 600,
              eventType: 'annotation',
              source: const Value('user'),
              description: const Value('felt sick'),
              createdAt: 0,
            ),
          );

      await service.applyReimport(
        diveId: diveId,
        diveData: {'dateTime': DateTime(2026, 9, 1, 9), 'events': freshEvents},
        now: DateTime(2026, 9, 3),
      );

      final events = await (db.select(
        db.diveProfileEvents,
      )..where((t) => t.diveId.equals(diveId))).get();
      expect(events.map((e) => e.id), isNot(contains('ev-old')));
      final kept = events.singleWhere((e) => e.id == 'ann-1');
      expect(kept.description, 'felt sick');
      expect(kept.hlc, isNull, reason: 'left as it was');
      expect(
        (await db.select(db.syncRecords).get()).map((r) => r.recordId),
        isNot(contains('ann-1')),
      );
    });

    test('a file that carries the kept annotation\'s own id does not '
        'duplicate it', () async {
      final diveId = await seedDive(notes: '', buddy: '');
      await seedSource(diveId, id: 'src-file');
      await db
          .into(db.diveProfileEvents)
          .insert(
            DiveProfileEventsCompanion.insert(
              id: 'ann-1',
              diveId: diveId,
              timestamp: 600,
              eventType: 'annotation',
              source: const Value('user'),
              description: const Value('felt sick'),
              createdAt: 0,
            ),
          );

      await service.applyReimport(
        diveId: diveId,
        diveData: {
          'dateTime': DateTime(2026, 9, 1, 9),
          'profileEvents': [
            {
              'eventType': 'annotation',
              'id': 'ann-1',
              'source': 'user',
              'timestamp': 600,
              'description': 'felt sick',
            },
            {'eventType': 'bookmark', 'timestamp': 30},
          ],
        },
        now: DateTime(2026, 9, 3),
      );

      final events = await (db.select(
        db.diveProfileEvents,
      )..where((t) => t.diveId.equals(diveId))).get();
      expect(events.where((e) => e.id == 'ann-1'), hasLength(1));
      expect(
        events.map((e) => e.eventType),
        unorderedEquals(['annotation', 'bookmark']),
      );
    });

    test(
      'a parsed event id already held by another dive gets a fresh id',
      () async {
        final diveId = await seedDive(notes: '', buddy: '');
        await seedSource(diveId, id: 'src-file');
        // The same backup restored once before, as another dive.
        await db
            .into(db.dives)
            .insert(
              DivesCompanion(
                id: const Value('other-dive'),
                diveDateTime: Value(
                  DateTime(2026, 8, 1).millisecondsSinceEpoch,
                ),
                createdAt: const Value(1),
                updatedAt: const Value(1),
              ),
            );
        await db
            .into(db.diveProfileEvents)
            .insert(
              DiveProfileEventsCompanion.insert(
                id: 'ev-taken',
                diveId: 'other-dive',
                timestamp: 30,
                eventType: 'bookmark',
                createdAt: 0,
              ),
            );

        await service.applyReimport(
          diveId: diveId,
          diveData: {
            'dateTime': DateTime(2026, 9, 1, 9),
            'events': [
              {'eventType': 'bookmark', 'id': 'ev-taken', 'timestamp': 30},
            ],
          },
          now: DateTime(2026, 9, 3),
        );

        final mine = await (db.select(
          db.diveProfileEvents,
        )..where((t) => t.diveId.equals(diveId))).get();
        expect(mine, hasLength(1));
        expect(mine.single.id, isNot('ev-taken'));
        final theirs = await (db.select(
          db.diveProfileEvents,
        )..where((t) => t.id.equals('ev-taken'))).getSingle();
        expect(theirs.diveId, 'other-dive');
      },
    );

    test('an annotation another dive holds is not copied over on a resync, '
        'where nothing would link it', () async {
      final diveId = await seedDive(notes: '', buddy: '');
      await seedSource(diveId, id: 'src-file');
      await db
          .into(db.dives)
          .insert(
            DivesCompanion(
              id: const Value('other-dive'),
              diveDateTime: Value(DateTime(2026, 8, 1).millisecondsSinceEpoch),
              createdAt: const Value(1),
              updatedAt: const Value(1),
            ),
          );
      await db
          .into(db.diveProfileEvents)
          .insert(
            DiveProfileEventsCompanion.insert(
              id: 'ann-taken',
              diveId: 'other-dive',
              timestamp: 30,
              eventType: 'annotation',
              source: const Value('user'),
              createdAt: 0,
            ),
          );

      await service.applyReimport(
        diveId: diveId,
        diveData: {
          'dateTime': DateTime(2026, 9, 1, 9),
          'events': [
            {
              'eventType': 'annotation',
              'id': 'ann-taken',
              'source': 'user',
              'timestamp': 30,
              'description': 'felt sick',
            },
          ],
        },
        now: DateTime(2026, 9, 3),
      );

      final mine = await (db.select(
        db.diveProfileEvents,
      )..where((t) => t.diveId.equals(diveId))).get();
      expect(mine, isEmpty);
    });

    group('a restored backup dive, whose import gave the diver\'s events '
        'fresh ids', () {
      // A backup restored beside the dive it came from: the import gave each
      // diver-authored event whose id the log held a fresh id, and kept no
      // record of the original. The file still carries the original.
      Future<String> seedRestored({required String keptId}) async {
        final diveId = await seedDive(notes: '', buddy: '');
        await seedSource(diveId, id: 'src-file');
        await db
            .into(db.diveProfileEvents)
            .insert(
              DiveProfileEventsCompanion.insert(
                id: keptId,
                diveId: diveId,
                timestamp: 30,
                eventType: 'bookmark',
                source: const Value('user'),
                description: const Value('buoy'),
                createdAt: 0,
              ),
            );
        return diveId;
      }

      Map<String, dynamic> fileWith(String eventId) => {
        'dateTime': DateTime(2026, 9, 1, 9),
        'events': [
          {
            'eventType': 'bookmark',
            'id': eventId,
            'source': 'user',
            'timestamp': 30,
            'description': 'buoy',
          },
        ],
      };

      Future<List<DiveProfileEvent>> eventsOf(String diveId) => (db.select(
        db.diveProfileEvents,
      )..where((t) => t.diveId.equals(diveId))).get();

      test('does not add a copy of a bookmark on each resync', () async {
        final diveId = await seedRestored(keptId: 'ev-copy');
        await db
            .into(db.dives)
            .insert(
              DivesCompanion(
                id: const Value('original-dive'),
                diveDateTime: Value(
                  DateTime(2026, 8, 1).millisecondsSinceEpoch,
                ),
                createdAt: const Value(1),
                updatedAt: const Value(1),
              ),
            );
        await db
            .into(db.diveProfileEvents)
            .insert(
              DiveProfileEventsCompanion.insert(
                id: 'ev-original',
                diveId: 'original-dive',
                timestamp: 30,
                eventType: 'bookmark',
                source: const Value('user'),
                description: const Value('buoy'),
                createdAt: 0,
              ),
            );

        for (final day in [3, 4]) {
          await service.applyReimport(
            diveId: diveId,
            diveData: fileWith('ev-original'),
            now: DateTime(2026, 9, day),
          );
        }

        expect((await eventsOf(diveId)).map((e) => e.id), ['ev-copy']);
      });

      test('does not add a copy once the original dive is gone', () async {
        final diveId = await seedRestored(keptId: 'ev-copy');

        await service.applyReimport(
          diveId: diveId,
          diveData: fileWith('ev-original'),
          now: DateTime(2026, 9, 3),
        );

        expect((await eventsOf(diveId)).map((e) => e.id), ['ev-copy']);
      });
    });

    test('leaves the events of a multi-source dive alone', () async {
      final diveId = await seedDive(notes: '', buddy: '');
      await seedSource(diveId, id: 'src-file');
      await seedSource(diveId, id: 'src-perdix', isPrimary: false);
      await seedEvent(diveId, id: 'ev-perdix');

      await service.applyReimport(
        diveId: diveId,
        diveData: {'dateTime': DateTime(2026, 9, 1, 9), 'events': freshEvents},
        now: DateTime(2026, 9, 3),
      );

      final events = await (db.select(
        db.diveProfileEvents,
      )..where((t) => t.diveId.equals(diveId))).get();
      expect(events.map((e) => e.id), ['ev-perdix']);
    });

    test('keeps the events when the fresh parse reports none', () async {
      // Same skip-if-absent rule as the profile, the switches and the
      // pressures: a parse that says nothing about events is not a parse
      // reporting that there are none.
      final diveId = await seedDive(notes: '', buddy: '');
      await seedSource(diveId, id: 'src-file');
      await seedEvent(diveId, id: 'ev-old');

      await service.applyReimport(
        diveId: diveId,
        diveData: {'dateTime': DateTime(2026, 9, 1, 9), 'maxDepth': 20.0},
        now: DateTime(2026, 9, 3),
      );

      final events = await (db.select(
        db.diveProfileEvents,
      )..where((t) => t.diveId.equals(diveId))).get();
      expect(events.map((e) => e.id), ['ev-old']);
    });

    test('logs the events it deleted and marks the fresh ones '
        'pending', () async {
      final diveId = await seedDive(notes: '', buddy: '');
      await seedSource(diveId, id: 'src-file');
      await seedEvent(diveId, id: 'ev-old');
      final syncRepository = SyncRepository(database: db);
      final serviceWithSync = DiveReimportService(
        db: db,
        syncRepository: syncRepository,
      );

      await serviceWithSync.applyReimport(
        diveId: diveId,
        diveData: {'dateTime': DateTime(2026, 9, 1, 9), 'events': freshEvents},
        now: DateTime(2026, 9, 3),
      );

      // A file's events carry no computer, so each deleted one has its own
      // tombstone: a dive-wide scope would also take, on a peer, the events
      // of a computer another device combined into the dive.
      final tombstones = await db.select(db.deletionLog).get();
      expect(
        tombstones
            .where((r) => r.entityType == 'diveProfileEvents')
            .map((r) => r.recordId),
        ['ev-old'],
      );
      expect(
        tombstones.where((r) => r.entityType == EventScopeTombstone.entityType),
        isEmpty,
      );
      final tombstone = tombstones.singleWhere(
        (r) => r.entityType == 'diveProfileEvents',
      );

      final pending = await syncRepository.getPendingRecords();
      final pendingEvents = [
        for (final record in pending)
          if (record.entityType == 'diveProfileEvents') record.recordId,
      ];
      final fresh = await (db.select(
        db.diveProfileEvents,
      )..where((t) => t.diveId.equals(diveId))).get();
      expect(pendingEvents, unorderedEquals(fresh.map((e) => e.id)));
      // The fresh events are newer than the delete, whatever their ids.
      final scopeClock = Hlc.parse(tombstone.originHlc!);
      for (final e in fresh) {
        expect(Hlc.parse(e.hlc!).compareTo(scopeClock), greaterThan(0));
      }
    });
  });

  group('source snapshot mirrors a computer re-parse', () {
    test('clears a snapshot column the fixed parse no longer '
        'reports', () async {
      final diveId = await seedDive(notes: '', buddy: '');
      await db
          .into(db.diveDataSources)
          .insert(
            DiveDataSourcesCompanion.insert(
              id: 'src-1',
              diveId: diveId,
              isPrimary: const Value(true),
              importedAt: DateTime.fromMillisecondsSinceEpoch(0),
              createdAt: DateTime.fromMillisecondsSinceEpoch(0),
              waterTemp: const Value(18.0),
              cns: const Value(44.0),
              otu: const Value(30.0),
              decoAlgorithm: const Value('buhlmann'),
              gradientFactorLow: const Value(30),
              gradientFactorHigh: const Value(70),
            ),
          );

      await service.applyReimport(
        diveId: diveId,
        diveData: {'dateTime': DateTime(2026, 9, 1, 9), 'maxDepth': 20.0},
        now: DateTime(2026, 9, 3),
      );

      final source = await (db.select(
        db.diveDataSources,
      )..where((t) => t.id.equals('src-1'))).getSingle();
      expect(source.waterTemp, isNull);
      expect(source.cns, isNull);
      expect(source.otu, isNull);
      expect(source.decoAlgorithm, isNull);
      expect(source.gradientFactorLow, isNull);
      expect(source.gradientFactorHigh, isNull);
    });

    test('snapshots the runtime, not the absent duration key or a derived '
        'bottom time', () async {
      // UDDF never sets `duration`, so reading it alone left the Sources panel
      // advertising the duration of the profile the resync had just deleted.
      // The source row stores the runtime the parse reports, never a bottom
      // time derived from the profile (issue #2421).
      final diveId = await seedDive(notes: '', buddy: '');
      await db
          .into(db.diveDataSources)
          .insert(
            DiveDataSourcesCompanion.insert(
              id: 'src-1',
              diveId: diveId,
              isPrimary: const Value(true),
              importedAt: DateTime.fromMillisecondsSinceEpoch(0),
              createdAt: DateTime.fromMillisecondsSinceEpoch(0),
              duration: const Value(99),
            ),
          );

      await service.applyReimport(
        diveId: diveId,
        diveData: {
          'dateTime': DateTime(2026, 9, 1, 9),
          'runtime': const Duration(minutes: 25),
          'profile': profileWithPressure,
        },
        now: DateTime(2026, 9, 3),
      );

      final source = await (db.select(
        db.diveDataSources,
      )..where((t) => t.id.equals('src-1'))).getSingle();
      expect(source.duration, 25 * 60);
    });

    test('derives the snapshot window the way the first import '
        'did', () async {
      final diveId = await seedDive(notes: '', buddy: '');
      await db
          .into(db.diveDataSources)
          .insert(
            DiveDataSourcesCompanion.insert(
              id: 'src-1',
              diveId: diveId,
              isPrimary: const Value(true),
              importedAt: DateTime.fromMillisecondsSinceEpoch(0),
              createdAt: DateTime.fromMillisecondsSinceEpoch(0),
            ),
          );

      final dateTime = DateTime(2026, 9, 1, 9);
      await service.applyReimport(
        diveId: diveId,
        diveData: {
          'dateTime': dateTime,
          'runtime': const Duration(minutes: 50),
        },
        now: DateTime(2026, 9, 3),
      );

      final source = await (db.select(
        db.diveDataSources,
      )..where((t) => t.id.equals('src-1'))).getSingle();
      expect(source.entryTime, dateTime);
      expect(source.exitTime, dateTime.add(const Duration(minutes: 50)));
    });
  });

  test('keeps the pressure history of a parsed tank the fresh samples '
      'do not cover', () async {
    // Both tanks are in the fresh parse, but only one carries pressure
    // samples: the series of the other is not the parse's to delete, and the
    // #276 cascade makes the loss unrecoverable.
    final diveId = await seedDive(notes: '', buddy: '');
    await seedSource(diveId, id: 'src-file');
    await seedTank(diveId, id: 'tank-a', tankOrder: 0);
    await seedTank(diveId, id: 'tank-b', tankOrder: 1);
    await TankPressureRepository().insertTankPressures(diveId, {
      'tank-a': [(timestamp: 0, pressure: 190.0)],
      'tank-b': [(timestamp: 900, pressure: 180.0)],
    });

    await service.applyReimport(
      diveId: diveId,
      diveData: {
        'tanks': [
          {'order': 0, 'startPressure': 200.0},
          {'order': 1, 'startPressure': 207.0},
        ],
        'profile': profileWithPressure,
      },
      now: DateTime(2026, 9, 3),
    );

    final untouched = await TankPressureRepository().getPressuresForTank(
      diveId,
      'tank-b',
    );
    expect(untouched.map((p) => p.timestamp), [900]);
    expect(untouched.single.pressure, 180.0);

    final replaced = await TankPressureRepository().getPressuresForTank(
      diveId,
      'tank-a',
    );
    expect(replaced.map((p) => p.timestamp), [0, 60, 1200]);
  });

  test('falls back to the parsed duration when no profile resolves '
      'a bottom time', () async {
    final diveId = await seedDive(notes: '', buddy: '');
    await seedSource(diveId, id: 'src-file');

    await service.applyReimport(
      diveId: diveId,
      diveData: {'maxDepth': 20.0, 'duration': const Duration(minutes: 33)},
      now: DateTime(2026, 9, 3),
    );

    final dive = await (db.select(
      db.dives,
    )..where((t) => t.id.equals(diveId))).getSingle();
    expect(dive.bottomTime, 33 * 60);
  });
}
