// A restored backup keeps the dive's record of the cylinders the diver
// removed (issue #5520), with its sources and computers renamed to the
// restored ones. Without it a re-parse of the restored dive paired the
// removed computer cylinder onto the stage the diver added at its order.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/export/uddf/uddf_export_profiles.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_export_service.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_repository.dart';
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart'
    as domain;
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart'
    as domain;

import '../../../../helpers/test_database.dart';
import '../../../../helpers/uddf_restore.dart';

void main() {
  const diverId = 'diver-restore-removed-cylinders';
  late AppDatabase db;
  late DiveRepository repository;
  late String computerId;
  final stamp = DateTime.utc(2026, 3, 1, 12);

  setUp(() async {
    db = await setUpTestDatabase();
    repository = DiveRepository();
    await DiverRepository().createDiver(
      domain.Diver(
        id: diverId,
        name: 'Test Diver',
        isDefault: true,
        createdAt: stamp,
        updatedAt: stamp,
      ),
    );
    computerId = (await DiveComputerRepository().createComputer(
      domain.DiveComputer(
        id: '',
        name: 'Perdix',
        model: 'Perdix',
        serialNumber: 'SN-1',
        diverId: diverId,
        createdAt: stamp,
        updatedAt: stamp,
      ),
    )).id;
  });

  tearDown(() async => tearDownTestDatabase());

  /// The download read air at index 0 and EAN32 at index 1. The diver
  /// removed the EAN32 and added a 50% stage, which took order 1.
  Future<void> seedDive() async {
    await repository.createDive(
      domain.Dive(
        id: 'dive-a',
        diveNumber: 1,
        diverId: diverId,
        dateTime: DateTime.utc(2026, 3, 1, 9),
        profile: const [
          domain.DiveProfilePoint(timestamp: 0, depth: 0),
          domain.DiveProfilePoint(timestamp: 60, depth: 20),
          domain.DiveProfilePoint(timestamp: 120, depth: 0),
        ],
        tanks: [
          domain.DiveTank(
            id: 'tank-air',
            gasMix: const domain.GasMix(),
            volume: 12,
            startPressure: 200,
            endPressure: 60,
            computerId: computerId,
            sourceTankIndex: 0,
          ),
          const domain.DiveTank(
            id: 'tank-stage',
            gasMix: domain.GasMix(o2: 50),
            volume: 7,
            order: 1,
          ),
        ],
      ),
    );
    await repository.saveComputerReading(
      DiveDataSourcesCompanion(
        id: const Value('src-a'),
        diveId: const Value('dive-a'),
        isPrimary: const Value(true),
        computerId: Value(computerId),
        computerModel: const Value('Perdix'),
        computerSerial: const Value('SN-1'),
        sourceFormat: const Value('dive_computer'),
        importedAt: Value(stamp),
        createdAt: Value(stamp),
      ),
    );
    await RemovedCylinders(
      reconciled: const {'src-a'},
      removed: [
        RemovedCylinder(
          tankOrder: 1,
          sourceTankIndex: 1,
          computerId: computerId,
          startPressure: 200,
          o2Percent: 32,
        ),
      ],
    ).write(
      db,
      SyncRepository(),
      diveId: 'dive-a',
      now: stamp.millisecondsSinceEpoch,
    );
  }

  /// A full backup of the diver's dives, each run read from the database as
  /// the settings export reads it.
  Future<String> backup() async {
    final dives = await repository.getAllDives(diverId: diverId);
    return UddfFullExportService().generateAllDataXmlForTest(
      dives: dives,
      loadDiveChunk: databaseUddfDiveChunks(
        diveRepository: repository,
        tankPressureRepository: TankPressureRepository(),
        fetchSources: repository.getSourcesForExport,
      ),
    );
  }

  Future<String> restoredDiveId() async => (await db.select(db.dives).get())
      .singleWhere((row) => row.id != 'dive-a')
      .id;

  Future<DiveDataSourcesData> sourceOf(String diveId) => (db.select(
    db.diveDataSources,
  )..where((t) => t.diveId.equals(diveId))).getSingle();

  Future<List<DiveTank>> tanksOf(String diveId) =>
      (db.select(db.diveTanks)..where((t) => t.diveId.equals(diveId))).get();

  test('the restored record names the restored source and computer', () async {
    await seedDive();

    await restoreUddfDives(await backup(), diverId: diverId);

    final diveId = await restoredDiveId();
    final source = await sourceOf(diveId);
    final record = await RemovedCylinders.read(db, diveId);
    expect(record.reconciled, {source.id});
    final removed = record.removed.single;
    expect(removed.computerId, source.computerId);
    expect(removed.computerId, isNotNull);
    expect(removed.sourceTankIndex, 1);
    expect(removed.tankOrder, 1);
    expect(removed.startPressure, 200);
    expect(removed.o2Percent, 32);
  });

  test('a dive with no record restores none', () async {
    await seedDive();
    await (db.update(db.dives)..where((t) => t.id.equals('dive-a'))).write(
      const DivesCompanion(removedCylinders: Value(null)),
    );

    await restoreUddfDives(await backup(), diverId: diverId);

    final diveId = await restoredDiveId();
    final row = await (db.select(
      db.dives,
    )..where((t) => t.id.equals(diveId))).getSingle();
    expect(row.removedCylinders, isNull);
  });

  test('a re-parse of the restored dive leaves the stage alone', () async {
    await seedDive();
    await restoreUddfDives(await backup(), diverId: diverId);
    final diveId = await restoredDiveId();
    final source = await sourceOf(diveId);

    await ReparseService(db: db).applyParsedUpdate(
      diveId: diveId,
      sourceRowId: source.id,
      parsed: pigeon.ParsedDive(
        fingerprint: 'fp',
        dateTimeYear: 2026,
        dateTimeMonth: 3,
        dateTimeDay: 1,
        dateTimeHour: 9,
        dateTimeMinute: 0,
        dateTimeSecond: 0,
        maxDepthMeters: 20.0,
        avgDepthMeters: 12.0,
        durationSeconds: 120,
        diveMode: 'oc',
        samples: [
          for (final (t, d) in const [(0, 0.0), (60, 20.0), (120, 0.0)])
            pigeon.ProfileSample(
              timeSeconds: t,
              depthMeters: d,
              gasMixIndex: 0,
            ),
        ],
        tanks: [
          pigeon.TankInfo(
            index: 0,
            gasMixIndex: 0,
            volumeLiters: 12.0,
            startPressureBar: 200.0,
            endPressureBar: 60.0,
          ),
          pigeon.TankInfo(
            index: 1,
            gasMixIndex: 1,
            volumeLiters: 11.0,
            startPressureBar: 200.0,
            endPressureBar: 200.0,
          ),
        ],
        gasMixes: [
          pigeon.GasMix(index: 0, o2Percent: 21.0, hePercent: 0.0),
          pigeon.GasMix(index: 1, o2Percent: 32.0, hePercent: 0.0),
        ],
        events: const [],
      ),
      descriptorVendor: 'Shearwater',
      descriptorProduct: 'Perdix',
      descriptorModel: 0,
      libdivecomputerVersion: null,
    );

    final tanks = await tanksOf(diveId);
    expect(tanks, hasLength(2));
    final stage = tanks.singleWhere((t) => t.tankOrder == 1);
    expect(stage.o2Percent, 50.0);
    expect(stage.volume, 7.0);
    expect(tanks.where((t) => t.o2Percent == 32.0), isEmpty);
  });
}
