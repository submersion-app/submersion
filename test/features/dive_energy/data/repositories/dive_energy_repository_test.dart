import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' hide Dive;
import 'package:submersion/features/dive_energy/data/repositories/dive_energy_repository.dart';
import 'package:submersion/features/dive_energy/data/services/dive_energy_exporter.dart';
import 'package:submersion/features/dive_energy/domain/entities/dive_energy_record.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import '../../../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late DiveEnergyRepository repository;

  setUp(() async {
    db = await setUpTestDatabase();
    repository = DiveEnergyRepository(db);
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

  test('HealthKit export is idempotent and reconciles owned updates', () async {
    await repository.upsertEstimate(
      diveId: 'dive-1',
      activeKilocalories: 300,
      method: 'met',
      algorithmVersion: 'met-v1',
      inputs: const {},
      parameters: const {},
    );
    final sink = _FakeSink();
    final exporter = DiveEnergyExporter(energy: repository, sink: sink);
    final dive = Dive(
      id: 'dive-1',
      dateTime: DateTime(2026, 1, 1, 9),
      entryTime: DateTime(2026, 1, 1, 9),
      exitTime: DateTime(2026, 1, 1, 10),
      runtime: const Duration(hours: 1),
    );

    expect(
      (await exporter.export(dive)).status,
      DiveEnergyExportStatus.exported,
    );
    expect(
      (await exporter.export(dive)).status,
      DiveEnergyExportStatus.alreadyCurrent,
    );
    expect(sink.writes, 1);

    await repository.setManualOverride(
      diveId: 'dive-1',
      activeKilocalories: 320,
    );
    expect(
      (await exporter.export(dive)).status,
      DiveEnergyExportStatus.exported,
    );
    expect(sink.deletes, ['healthkit-1']);
    expect(sink.writes, 2);
  });

  test('external provenance is not exported a second time', () async {
    await repository.upsertImported(
      diveId: 'dive-1',
      activeKilocalories: 280,
      sourceId: 'external-workout',
      sourceName: 'Apple Watch',
    );
    final sink = _FakeSink();
    final result = await DiveEnergyExporter(
      energy: repository,
      sink: sink,
    ).export(Dive(id: 'dive-1', dateTime: DateTime(2026, 1, 1)));

    expect(result.status, DiveEnergyExportStatus.skippedExternal);
    expect(sink.writes, 0);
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
    final sink = _FakeSink();
    final result = await DiveEnergyExporter(
      energy: repository,
      sink: sink,
    ).export(Dive(id: 'dive-1', dateTime: DateTime(2026, 1, 1)));

    expect(result.status, DiveEnergyExportStatus.skippedExternal);
    expect(sink.writes, 0);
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

class _FakeSink implements DiveEnergyExportSink {
  int writes = 0;
  final List<String> deletes = [];

  @override
  Future<String?> writeDiveEnergyWorkout({
    required DateTime start,
    required DateTime end,
    required double activeKilocalories,
  }) async {
    writes++;
    return 'healthkit-$writes';
  }

  @override
  Future<bool> deleteOwnedDiveEnergyWorkout(String uuid) async {
    deletes.add(uuid);
    return true;
  }
}
