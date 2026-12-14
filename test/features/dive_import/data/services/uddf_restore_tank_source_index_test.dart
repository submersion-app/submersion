// A restored backup keeps the computer index and computer of each cylinder,
// so a re-parse pairs the restored cylinders as it paired the originals.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/export/uddf/uddf_full_export_service.dart';
import 'package:submersion/features/dive_computer/data/services/reparse_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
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
  const diverId = 'diver-restore-tank-index';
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

  /// The download read air at index 0 (never breathed) and EAN32 at index 1;
  /// the diver removed the air, so the EAN32 is now first, at order 0.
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
            id: 'tank-ean32',
            gasMix: const domain.GasMix(o2: 32),
            volume: 12,
            startPressure: 200,
            endPressure: 60,
            computerId: computerId,
            sourceTankIndex: 1,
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
  }

  Future<String> backup() async {
    final dives = await repository.getAllDives(diverId: diverId);
    final profiles = await repository.getMergedProfilesForDives([
      for (final dive in dives) dive.id,
    ]);
    return UddfFullExportService().generateAllDataXmlForTest(
      dives: [
        for (final dive in dives)
          dive.copyWith(profile: profiles[dive.id] ?? dive.profile),
      ],
      dataSources: await repository.getSourcesForExport([
        for (final dive in dives) dive.id,
      ]),
    );
  }

  Future<String> restoredDiveId() async => (await db.select(db.dives).get())
      .singleWhere((row) => row.id != 'dive-a')
      .id;

  Future<List<DiveTank>> tanksOf(String diveId) =>
      (db.select(db.diveTanks)..where((t) => t.diveId.equals(diveId))).get();

  test('a restored cylinder keeps its computer index and computer', () async {
    await seedDive();

    await restoreUddfDives(await backup(), diverId: diverId);

    final diveId = await restoredDiveId();
    final source = await (db.select(
      db.diveDataSources,
    )..where((t) => t.diveId.equals(diveId))).getSingle();
    final tank = (await tanksOf(diveId)).single;
    expect(tank.tankOrder, 0);
    expect(tank.sourceTankIndex, 1);
    expect(source.computerId, isNotNull);
    expect(tank.computerId, source.computerId);
  });

  test('a re-parse of the restored dive keeps the EAN32 cylinder', () async {
    await seedDive();
    await restoreUddfDives(await backup(), diverId: diverId);
    final diveId = await restoredDiveId();
    final source = await (db.select(
      db.diveDataSources,
    )..where((t) => t.diveId.equals(diveId))).getSingle();
    final restored = (await tanksOf(diveId)).single;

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
              gasMixIndex: 1,
            ),
        ],
        tanks: [
          pigeon.TankInfo(index: 0, gasMixIndex: 0),
          pigeon.TankInfo(
            index: 1,
            gasMixIndex: 1,
            volumeLiters: 12.0,
            startPressureBar: 200.0,
            endPressureBar: 60.0,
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

    final kept = (await tanksOf(
      diveId,
    )).singleWhere((t) => t.id == restored.id);
    expect(kept.o2Percent, 32.0);
    expect(kept.sourceTankIndex, 1);
  });
}
