import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/features/dive_import/data/repositories/health_export_record_store.dart';
import 'package:submersion/features/dive_import/data/services/dive_export_facts.dart';
import 'package:submersion/features/dive_import/data/services/health_export_runner.dart';
import 'package:submersion/features/dive_import/data/services/health_export_version.dart';
import '../../../dive_import/fakes/fake_health_export_service.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' hide Dive;
import 'package:submersion/features/dive_energy/data/repositories/dive_energy_repository.dart';
import 'package:submersion/features/dive_energy/data/services/dive_energy_exporter.dart';
import 'package:submersion/features/dive_energy/domain/entities/dive_energy_record.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import '../../../../helpers/test_database.dart';

import 'package:submersion/features/dive_import/domain/entities/workout_payload.dart';
import 'package:submersion/features/dive_import/domain/services/health_export_service.dart';

class _InterruptedHealth extends FakeHealthExportService {
  bool interrupt = false;
  @override
  Future<SavedWorkout> saveWorkout(WorkoutPayload payload) async {
    final current = workouts[payload.diveId];
    if (current?.syncVersion == payload.syncVersion &&
        current?.activeKilocalories != payload.activeKilocalories) {
      throw const HealthExportException('energyVersionConflict');
    }
    final saved = await super.saveWorkout(payload);
    if (interrupt) throw const HealthExportException('saveFailed');
    return saved;
  }
}

void main() {
  late AppDatabase db;
  late DiveEnergyRepository repository;
  late _InterruptedHealth health;
  late HealthExportRunner runner;
  late HealthExportRecordStore records;
  Future<HealthExportOutcome> export() => runner.exportDive('dive-1');

  setUp(() async {
    db = await setUpTestDatabase();
    repository = DiveEnergyRepository(db);
    SharedPreferences.setMockInitialValues({});
    health = _InterruptedHealth();
    records = HealthExportRecordStore(await SharedPreferences.getInstance());
    runner = HealthExportRunner(
      service: health,
      records: records,
      loadDive: (id) async => Dive(
        id: id,
        dateTime: DateTime.utc(2026, 1, 1, 9),
        runtime: const Duration(hours: 1),
      ),
      loadFacts: (id) => readDiveExportFacts(db, id),
      energy: DiveEnergyExporter(repository),
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: const Value('dive-1'),
            diveDateTime: Value(DateTime(2026, 1, 1, 9).millisecondsSinceEpoch),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
  });

  tearDown(tearDownTestDatabase);

  test(
    'resolution prefers manual and retains imported values on recalc',
    () async {
      await repository.upsertEstimate(
        diveId: 'dive-1',
        activeKilocalories: 300,
        method: 'met',
        algorithmVersion: 'met-v1',
        inputs: {'bodyWeightKg': 70},
        parameters: {'met': 5.5},
      );
      await repository.upsertImported(
        diveId: 'dive-1',
        activeKilocalories: 280,
        sourceId: 'external-workout',
        sourceName: 'Apple Watch',
      );
      expect(
        (await repository.resolvedForDive('dive-1'))!.activeKilocalories,
        280,
      );

      await repository.setManualOverride(
        diveId: 'dive-1',
        activeKilocalories: 250,
      );
      expect(
        (await repository.resolvedForDive('dive-1'))!.provenance,
        DiveEnergyProvenance.manual,
      );

      await repository.upsertEstimate(
        diveId: 'dive-1',
        activeKilocalories: 350,
        method: 'met',
        algorithmVersion: 'met-v1',
        inputs: {'bodyWeightKg': 80},
        parameters: {'met': 5.5},
      );
      final candidates = await repository.candidatesForDive('dive-1');
      expect(candidates, hasLength(3));
      expect(
        candidates
            .singleWhere((c) => c.provenance == DiveEnergyProvenance.imported)
            .activeKilocalories,
        280,
      );
      expect(
        (await repository.resolvedForDive('dive-1'))!.activeKilocalories,
        250,
      );
    },
  );

  test(
    'interrupted replacement cannot acknowledge a later correction',
    () async {
      Future<void> set(double kcal) => repository.setManualOverride(
        diveId: 'dive-1',
        activeKilocalories: kcal,
      );
      await set(200);
      expect(await export(), HealthExportOutcome.saved);
      await set(250);
      health.interrupt = true;
      expect(await export(), HealthExportOutcome.failed);
      final interrupted = health.workouts.values.single;
      expect(interrupted.activeKilocalories, 250);
      expect(await export(), HealthExportOutcome.failed);
      expect(
        health.workouts.values.single.syncVersion,
        interrupted.syncVersion,
      );
      await set(290);
      expect(await export(), HealthExportOutcome.failed);
      expect(
        health.workouts.values.single.syncVersion,
        nextHealthExportVersion(interrupted.syncVersion),
      );
      health.interrupt = false;
      await set(320);
      expect(await export(), HealthExportOutcome.saved);
      final repaired = health.workouts.values.single;
      expect(
        repaired.syncVersion,
        nextHealthExportVersion(
          nextHealthExportVersion(interrupted.syncVersion),
        ),
      );
      expect(repaired.activeKilocalories, 320);
      expect(
        await repository.exportedFingerprint('dive-1'),
        '${repaired.syncVersion}',
      );
      expect(await export(), HealthExportOutcome.upToDate);
    },
  );

  test('HealthKit export is idempotent and reconciles owned updates', () async {
    await repository.upsertEstimate(
      diveId: 'dive-1',
      activeKilocalories: 300,
      method: 'met',
      algorithmVersion: 'met-v1',
      inputs: const {},
      parameters: const {},
    );
    expect(await export(), HealthExportOutcome.saved);
    final first = health.workouts['dive-1']!;
    expect(first.activeKilocalories, 300);
    expect(await export(), HealthExportOutcome.upToDate);
    expect(health.saveCalls, hasLength(1));
    final receipt = await repository.exportedExternalRecordId('dive-1');
    expect(receipt, 'workout-dive-1-${first.syncVersion}');
    await repository.setManualOverride(
      diveId: 'dive-1',
      activeKilocalories: 320,
    );
    health.failures['dive-1'] = 'saveFailed';
    expect(await export(), HealthExportOutcome.failed);
    expect(health.workouts['dive-1'], first);
    expect(await repository.exportedExternalRecordId('dive-1'), receipt);
    health.failures.clear();
    expect(await export(), HealthExportOutcome.saved);
    final second = health.workouts.values.single;
    expect(second.syncVersion, greaterThan(first.syncVersion));
    expect(second.activeKilocalories, 320);
    expect(
      await repository.exportedFingerprint('dive-1'),
      '${second.syncVersion}',
    );
    await repository.clearManualOverride('dive-1');
    expect(await export(), HealthExportOutcome.saved);
    expect(health.workouts.values.single.activeKilocalories, 300);
    await repository.upsertMeasured(
      diveId: 'dive-1',
      activeKilocalories: 280,
      sourceId: 'foreign',
      sourceName: 'watch',
    );
    expect(await export(), HealthExportOutcome.removed);
    expect(health.deleteCalls, ['dive-1']);
    expect(await repository.exportedExternalRecordId('dive-1'), isNull);
  });

  group('when Health keeps the workout of a later edit', () {
    // Saved by another of the diver's devices, before its edit synced here.
    Future<WorkoutPayload> holdLater({double? kcal}) async {
      final version = (await readDiveExportFacts(db, 'dive-1'))!.syncVersion;
      return health.workouts['dive-1'] = WorkoutPayload(
        diveId: 'dive-1',
        start: DateTime.utc(2026, 1, 1, 9),
        end: DateTime.utc(2026, 1, 1, 10),
        syncVersion: version + 1000000000,
        activeKilocalories: kcal,
      );
    }

    test('notes its calories and looks again until they match', () async {
      final later = await holdLater(kcal: 500);
      await repository.setManualOverride(
        diveId: 'dive-1',
        activeKilocalories: 300,
      );

      expect(await export(), HealthExportOutcome.saved);

      expect(health.workouts['dive-1'], later);
      final record = records.recordFor('dive-1')!;
      expect(record.mayHoldEnergy, isTrue);
      expect(record.isEnergyDue('manual:1', canSaveEnergy: true), isTrue);
      expect(
        await repository.exportedEnergy(
          'dive-1',
          workoutUuid: record.workoutUuid,
        ),
        500,
      );

      // Still not there: asked again, at no higher a version, so the later
      // edit is never replaced by this one.
      expect(await export(), HealthExportOutcome.upToDate);
      expect(await export(), HealthExportOutcome.upToDate);
      expect(health.saveCalls, hasLength(3));
      expect(
        records.recordFor('dive-1')!.copyWith(exportedAt: record.exportedAt),
        record,
      );
      expect(health.workouts['dive-1'], later);

      // The later edit arrives, so this device's calories are right for it.
      await db
          .update(db.dives)
          .write(
            DivesCompanion(updatedAt: Value(later.syncVersion ~/ 1000000 + 1)),
          );
      expect(await export(), HealthExportOutcome.saved);
      expect(health.workouts['dive-1']!.activeKilocalories, 300);
      expect(await export(), HealthExportOutcome.upToDate);
      expect(health.saveCalls, hasLength(4));
    });

    test('remembers energy this device has none of its own for', () async {
      await holdLater(kcal: 500);

      expect(await export(), HealthExportOutcome.saved);

      expect(records.recordFor('dive-1')!.mayHoldEnergy, isTrue);
      expect(records.recordFor('dive-1')!.energyOmitted, isTrue);
    });

    test('is done when the calories are the ones asked for', () async {
      await holdLater(kcal: 300);
      await repository.setManualOverride(
        diveId: 'dive-1',
        activeKilocalories: 300,
      );

      expect(await export(), HealthExportOutcome.saved);
      expect(await export(), HealthExportOutcome.upToDate);
      expect(health.saveCalls, hasLength(1));
    });
  });

  test('unchanged correction keeps receipt until ownership changes', () async {
    Future<void> correct() =>
        repository.setManualOverride(diveId: 'dive-1', activeKilocalories: 200);
    await correct();
    expect(await export(), HealthExportOutcome.saved);
    await correct();
    expect(await export(), HealthExportOutcome.upToDate);
    expect(
      await runner.exportDive('dive-1', diverId: 'other'),
      HealthExportOutcome.removed,
    );
    expect(await repository.exportedExternalRecordId('dive-1'), isNull);
    expect(health.workouts, isEmpty);
  });

  test('a clock rollback cannot hide a changed manual value', () async {
    await repository.setManualOverride(
      diveId: 'dive-1',
      activeKilocalories: 200,
    );
    final future = DateTime.now()
        .add(const Duration(days: 1))
        .millisecondsSinceEpoch;
    await db
        .update(db.diveEnergyRecords)
        .write(DiveEnergyRecordsCompanion(updatedAt: Value(future)));
    expect(await export(), HealthExportOutcome.saved);
    await repository.setManualOverride(
      diveId: 'dive-1',
      activeKilocalories: 250,
    );
    expect(await export(), HealthExportOutcome.saved);
    expect(health.workouts.values.single.activeKilocalories, 250);
  });

  test('external provenance is not exported a second time', () async {
    await repository.upsertImported(
      diveId: 'dive-1',
      activeKilocalories: 280,
      sourceId: 'external-workout',
      sourceName: 'Apple Watch',
    );
    expect(await export(), HealthExportOutcome.notExportable);
    expect(health.saveCalls, isEmpty);
    expect(health.deleteCalls, isEmpty);
  });

  test('manual correction does not duplicate an external workout', () async {
    await repository.upsertImported(
      diveId: 'dive-1',
      activeKilocalories: 280,
      sourceId: 'external-workout',
      sourceName: 'Another app',
    );
    await repository.setManualOverride(
      diveId: 'dive-1',
      activeKilocalories: 300,
    );
    expect(await export(), HealthExportOutcome.notExportable);
    expect(health.saveCalls, isEmpty);
    expect(health.deleteCalls, isEmpty);
  });

  test('measured and manual candidates can be cleared and inspected', () async {
    await repository.upsertMeasured(
      diveId: 'dive-1',
      activeKilocalories: 190,
      sourceId: 'watch-1',
      sourceName: 'Dive computer',
      inputs: {'sampleCount': 12},
    );
    await repository.setManualOverride(
      diveId: 'dive-1',
      activeKilocalories: 200,
      parameters: {'reason': 'dive log correction'},
    );

    expect(await repository.exportedFingerprint('dive-1'), isNull);
    expect(await repository.exportedExternalRecordId('dive-1'), isNull);
    expect(
      (await repository.candidatesForDive(
        'dive-1',
      )).map((candidate) => candidate.provenance),
      containsAll([DiveEnergyProvenance.measured, DiveEnergyProvenance.manual]),
    );

    await repository.clearManualOverride('dive-1');
    expect(
      (await repository.candidatesForDive(
        'dive-1',
      )).map((candidate) => candidate.provenance),
      [DiveEnergyProvenance.measured],
    );
  });

  for (final order in [
    ['a', 'b'],
    ['b', 'a'],
  ]) {
    test('equal candidates resolve the same way when read $order', () async {
      for (final id in order) {
        await db
            .into(db.diveEnergyRecords)
            .insert(
              DiveEnergyRecordsCompanion.insert(
                id: id,
                diveId: 'dive-1',
                candidateKey: 'imported:Health:$id',
                activeKilocalories: id == 'a' ? 280 : 310,
                provenance: DiveEnergyProvenance.imported.name,
                createdAt: 1000,
                updatedAt: 1000,
              ),
            );
      }

      expect((await repository.resolvedForDive('dive-1'))!.id, 'a');
      final rows = await db.select(db.diveEnergyRecords).get();
      expect((rows..sort(DiveEnergyRepository.compareRows)).map((r) => r.id), [
        'a',
        'b',
      ]);
    });
  }

  test('the later of two imported candidates wins', () async {
    for (final (id, updatedAt) in [('a', 1000), ('b', 2000)]) {
      await db
          .into(db.diveEnergyRecords)
          .insert(
            DiveEnergyRecordsCompanion.insert(
              id: id,
              diveId: 'dive-1',
              candidateKey: 'imported:Health:$id',
              activeKilocalories: 280,
              provenance: DiveEnergyProvenance.imported.name,
              createdAt: 1000,
              updatedAt: updatedAt,
            ),
          );
    }

    expect((await repository.resolvedForDive('dive-1'))!.id, 'b');
  });

  test('rejects non-positive or non-finite energy values', () async {
    expect(
      () => repository.upsertEstimate(
        diveId: 'dive-1',
        activeKilocalories: 0,
        method: 'met',
        algorithmVersion: 'met-v1',
        inputs: const {},
        parameters: const {},
      ),
      throwsArgumentError,
    );
    expect(
      () => repository.upsertImported(
        diveId: 'dive-1',
        activeKilocalories: double.infinity,
        sourceId: 'source',
        sourceName: 'Health',
      ),
      throwsArgumentError,
    );
  });
}
