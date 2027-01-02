import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/features/change_log/data/repositories/change_log_repository.dart';
import 'package:submersion/features/change_log/data/services/change_log_operation_undo.dart';
import 'package:submersion/features/change_log/data/services/change_log_revert_service.dart';
import 'package:submersion/features/dive_energy/data/repositories/dive_energy_repository.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/profile_series_repository.dart';
import 'package:submersion/features/dive_log/data/services/dive_consolidation_service.dart';
import 'package:submersion/features/dive_log/data/services/dive_merge_service.dart';
import 'package:submersion/features/dive_log/data/services/dive_split_service.dart';
import 'package:submersion/features/dive_log/data/services/dive_uncombine_service.dart';
import 'package:submersion/features/dive_log/domain/codecs/profile_sample.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;

import '../../../../helpers/test_database.dart';

/// Reverting a split, an uncombine or a combine from History puts the
/// profile series back as they were: those operations move, re-zero, trim
/// and copy series rows, which the log records only for an operation that
/// opts in to its machine rows.
void main() {
  late AppDatabase db;
  late DiveRepository diveRepo;
  late ProfileSeriesRepository profileSeries;

  final baseTime = DateTime.utc(2026, 5, 7, 14, 6).millisecondsSinceEpoch;

  setUp(() async {
    db = await setUpTestDatabase();
    diveRepo = DiveRepository();
    profileSeries = ProfileSeriesRepository();
    final fk = await db.customSelect('PRAGMA foreign_keys').getSingle();
    expect(fk.data.values.first, 1);
    await db
        .into(db.divers)
        .insert(
          DiversCompanion.insert(
            id: 'diver1',
            name: 'Test Diver',
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    for (final id in ['dc-a', 'dc-b']) {
      await db
          .into(db.diveComputers)
          .insert(
            DiveComputersCompanion.insert(
              id: id,
              name: id,
              createdAt: 0,
              updatedAt: 0,
            ),
          );
    }
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  Future<String> operationLabelled(String label) async => (await (db.select(
    db.changeLogOperations,
  )..where((o) => o.label.equals(label))).get()).single.id;

  Future<bool> undo(String operationId) => undoChangeLogOperation(
    operationId,
    revert: ChangeLogRevertService(afterDiveWrites: (_) {}),
  );

  Future<List<String>> fkViolations() async => [
    for (final r in await db.customSelect('PRAGMA foreign_key_check').get())
      r.data.toString(),
  ];

  Future<Set<String>> diveIds() async => {
    for (final d in await db.select(db.dives).get()) d.id,
  };

  group('a split', () {
    Future<void> insertSource(
      String id,
      String computerId, {
      required bool isPrimary,
      required int createdDay,
      int offsetSeconds = 0,
    }) => db
        .into(db.diveDataSources)
        .insert(
          DiveDataSourcesCompanion(
            id: Value(id),
            diveId: const Value('dive-1'),
            computerId: Value(computerId),
            isPrimary: Value(isPrimary),
            timeOffsetSeconds: Value(offsetSeconds),
            importedAt: Value(DateTime.utc(2026, 1, createdDay)),
            createdAt: Value(DateTime.utc(2026, 1, createdDay)),
          ),
        );

    test('reverted from History leaves one live profile and the second '
        "source's samples where they were", () async {
      await db
          .into(db.dives)
          .insert(
            DivesCompanion(
              id: const Value('dive-1'),
              diveDateTime: Value(baseTime),
              computerId: const Value('dc-a'),
              createdAt: Value(baseTime),
              updatedAt: Value(baseTime),
            ),
          );
      await insertSource('src-a', 'dc-a', isPrimary: true, createdDay: 1);
      await insertSource(
        'src-b',
        'dc-b',
        isPrimary: false,
        createdDay: 2,
        offsetSeconds: 120,
      );
      final profileA = await profileSeries.insertSeries(
        diveId: 'dive-1',
        computerId: 'dc-a',
        sourceId: 'src-a',
        samples: const [
          ProfileSample(timestamp: 0, depth: 10.0),
          ProfileSample(timestamp: 600, depth: 12.0),
        ],
        now: 1000,
      );
      final profileB = await profileSeries.insertSeries(
        diveId: 'dive-1',
        computerId: 'dc-b',
        sourceId: 'src-b',
        isPrimary: false,
        samples: const [
          ProfileSample(timestamp: 120, depth: 11.0),
          ProfileSample(timestamp: 720, depth: 13.0),
        ],
        now: 1000,
      );

      await (db.update(
        db.diveComputers,
      )..where((c) => c.id.equals('dc-a'))).write(
        const DiveComputersCompanion(
          manufacturer: Value('Apple'),
          model: Value('Apple Watch'),
        ),
      );
      final energy = DiveEnergyRepository();
      await energy.upsertImported(
        diveId: 'dive-1',
        activeKilocalories: 150,
        sourceId: 'workout-1',
        sourceName: 'Apple Watch',
      );

      await DiveSplitService(
        diveRepo,
      ).split(diveId: 'dive-1', sourceId: 'src-a');
      expect(await energy.candidatesForDive('dive-1'), isEmpty);

      expect(
        await undo(await operationLabelled(ChangeLogLabels.splitDive)),
        isTrue,
      );
      expect((await energy.resolvedForDive('dive-1'))?.activeKilocalories, 150);

      expect(await diveIds(), {'dive-1'});
      final series = await profileSeries.getSeriesForDive('dive-1');
      expect(series.map((s) => s.id).toSet(), {profileA, profileB});
      expect(series.where((s) => s.isPrimary).map((s) => s.id), [profileA]);
      final b = series.singleWhere((s) => s.id == profileB);
      expect(b.samples.map((p) => p.timestamp), [120, 720]);
      final dive = await (db.select(
        db.dives,
      )..where((t) => t.id.equals('dive-1'))).getSingle();
      expect(dive.diveDateTime, baseTime);
      expect(dive.computerId, 'dc-a');
      expect(await fkViolations(), isEmpty);
    });
  });

  group('an uncombine', () {
    Future<void> seedImport(
      String id, {
      required DateTime entry,
      required int runtimeMin,
      required double depth,
    }) async {
      await diveRepo.createDive(
        domain.Dive(
          id: id,
          diverId: 'diver1',
          dateTime: entry,
          entryTime: entry,
          runtime: Duration(minutes: runtimeMin),
          maxDepth: depth,
          profile: [
            const domain.DiveProfilePoint(timestamp: 0, depth: 0),
            domain.DiveProfilePoint(timestamp: runtimeMin * 30, depth: depth),
            domain.DiveProfilePoint(timestamp: runtimeMin * 60, depth: 0),
          ],
        ),
      );
      await db
          .into(db.diveDataSources)
          .insert(
            DiveDataSourcesCompanion.insert(
              id: 'src-$id',
              diveId: id,
              importedAt: DateTime.utc(2026, 7, 1),
              createdAt: DateTime.utc(2026, 7, 1),
            ).copyWith(
              isPrimary: const Value(true),
              maxDepth: Value(depth),
              sourceFileName: Value('$id.uddf'),
            ),
          );
    }

    test('reverted from History restores the untrimmed series', () async {
      await seedImport(
        'a',
        entry: DateTime.utc(2026, 7, 1, 9),
        runtimeMin: 30,
        depth: 10,
      );
      await seedImport(
        'b',
        entry: DateTime.utc(2026, 7, 1, 10),
        runtimeMin: 20,
        depth: 20,
      );
      final mergedId = (await DiveMergeService(
        diveRepo,
      ).apply(['a', 'b'])).mergedDive.id;
      Future<Map<String, List<int>>> seriesOf(String diveId) async => {
        for (final s in await profileSeries.getSeriesForDive(diveId))
          s.id: [for (final p in s.samples) p.timestamp],
      };
      final before = await seriesOf(mergedId);
      expect(before, isNotEmpty);
      final energy = DiveEnergyRepository();
      await energy.setManualOverride(diveId: mergedId, activeKilocalories: 300);

      await DiveUncombineService(diveRepo).separate(diveId: mergedId);
      expect(await energy.candidatesForDive(mergedId), isEmpty);

      expect(
        await undo(await operationLabelled(ChangeLogLabels.splitDive)),
        isTrue,
      );

      expect(await diveIds(), {mergedId});
      expect(await seriesOf(mergedId), before);
      expect((await energy.resolvedForDive(mergedId))?.activeKilocalories, 300);
      expect(await fkViolations(), isEmpty);
    });
  });

  group('a combine', () {
    Future<void> seedDownload(
      String id, {
      required DateTime entry,
      required String computerId,
    }) async {
      await diveRepo.createDive(
        domain.Dive(
          id: id,
          dateTime: entry,
          entryTime: entry,
          runtime: const Duration(minutes: 30),
          maxDepth: 18,
        ),
      );
      await (db.update(db.dives)..where((t) => t.id.equals(id))).write(
        DivesCompanion(computerId: Value(computerId)),
      );
      await db
          .into(db.diveDataSources)
          .insert(
            DiveDataSourcesCompanion.insert(
              id: 'src-$id',
              diveId: id,
              importedAt: DateTime.utc(2026, 7, 1),
              createdAt: DateTime.utc(2026, 7, 1),
            ).copyWith(
              isPrimary: const Value(true),
              computerId: Value(computerId),
            ),
          );
    }

    test('reverted from History takes the folded series off the target and '
        'puts the Apple Health record and active energy back', () async {
      await seedDownload(
        't',
        entry: DateTime.utc(2026, 7, 1, 9),
        computerId: 'dc-a',
      );
      await seedDownload(
        's',
        entry: DateTime.utc(2026, 7, 1, 9, 1),
        computerId: 'dc-b',
      );
      final targetSeries = await profileSeries.insertSeries(
        diveId: 't',
        computerId: 'dc-a',
        sourceId: 'src-t',
        samples: const [ProfileSample(timestamp: 0, depth: 1.0)],
        now: 1000,
      );
      final secondarySeries = await profileSeries.insertSeries(
        diveId: 's',
        computerId: 'dc-b',
        sourceId: 'src-s',
        samples: const [ProfileSample(timestamp: 0, depth: 2.0)],
        now: 1000,
      );
      await db
          .into(db.diveHealthRecords)
          .insert(
            DiveHealthRecordsCompanion.insert(
              id: 'health-s',
              diveId: 's',
              fetchedAt: 1000,
              createdAt: 1000,
              updatedAt: 1000,
            ),
          );
      await DiveEnergyRepository().upsertImported(
        diveId: 's',
        activeKilocalories: 120,
        sourceId: 'com.apple.workout',
        sourceName: 'Apple Watch',
      );
      final energyBefore = await db.select(db.diveEnergyRecords).get();

      await DiveConsolidationService(
        diveRepo,
      ).apply(targetDiveId: 't', secondaryDiveIds: ['s']);
      expect(await profileSeries.getSeriesForDive('t'), hasLength(2));

      expect(
        await undo(await operationLabelled(ChangeLogLabels.merge)),
        isTrue,
      );

      expect(await diveIds(), {'t', 's'});
      expect((await profileSeries.getSeriesForDive('t')).map((s) => s.id), [
        targetSeries,
      ]);
      expect((await profileSeries.getSeriesForDive('s')).map((s) => s.id), [
        secondarySeries,
      ]);
      // Every column but the stamp of the move back.
      expect(
        [
          for (final r in await db.select(db.diveEnergyRecords).get())
            r.copyWith(updatedAt: 0),
        ],
        [for (final r in energyBefore) r.copyWith(updatedAt: 0)],
      );
      final health = await (db.select(
        db.diveHealthRecords,
      )..where((t) => t.id.equals('health-s'))).getSingle();
      expect(health.diveId, 's');
      expect(await fkViolations(), isEmpty);
    });

    test('reverted from History is whole after its estimate went', () async {
      await seedDownload(
        't',
        entry: DateTime.utc(2026, 7, 1, 9),
        computerId: 'dc-a',
      );
      await seedDownload(
        's',
        entry: DateTime.utc(2026, 7, 1, 9, 1),
        computerId: 'dc-b',
      );
      final energy = DiveEnergyRepository();
      await energy.upsertEstimate(
        diveId: 's',
        activeKilocalories: 200,
        method: 'met',
        algorithmVersion: 'met-v1',
        inputs: const {},
        parameters: const {},
      );

      await DiveConsolidationService(
        diveRepo,
      ).apply(targetDiveId: 't', secondaryDiveIds: ['s']);
      // As the next save to Apple Health does without a weight.
      await energy.clearEstimate('t');

      expect(
        await undo(await operationLabelled(ChangeLogLabels.merge)),
        isTrue,
      );
      expect(await diveIds(), {'t', 's'});
      expect((await energy.resolvedForDive('s'))?.activeKilocalories, 200);
    });

    test('undone keeps no copy of energy that is back in place', () async {
      await seedDownload(
        't',
        entry: DateTime.utc(2026, 7, 1, 9),
        computerId: 'dc-a',
      );
      await seedDownload(
        's',
        entry: DateTime.utc(2026, 7, 1, 9, 1),
        computerId: 'dc-b',
      );
      await DiveEnergyRepository().setManualOverride(
        diveId: 't',
        activeKilocalories: 300,
      );
      final service = DiveConsolidationService(diveRepo);
      final outcome = await service.apply(
        targetDiveId: 't',
        secondaryDiveIds: ['s'],
      );

      await service.undo(outcome.snapshot);
      await operationLabelled(ChangeLogLabels.undoMerge);

      // A revert would report the row as one it could not bring back.
      await ChangeLogRepository().settleAll();
      final copies = await db
          .customSelect(
            'SELECT 1 FROM change_log_events '
            "WHERE table_name = 'dive_energy_records' AND action = 'D'",
          )
          .get();
      expect(copies, isEmpty);
    });
  });
}
