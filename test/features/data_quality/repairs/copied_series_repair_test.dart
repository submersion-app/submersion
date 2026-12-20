import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart' hide DiveComputer;
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/data_quality/data/repositories/quality_findings_repository.dart';
import 'package:submersion/features/data_quality/data/services/quality_repair_executor.dart';
import 'package:submersion/features/data_quality/data/services/quality_scan_service.dart';
import 'package:submersion/features/data_quality/domain/entities/quality_finding.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_repository.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    as domain;
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';

import '../../../helpers/global_test_defaults.dart';
import '../../../helpers/test_database.dart';

/// Issue #5608: the repair that removes a pressure series copied onto the
/// wrong cylinder.
void main() {
  late DiveRepository diveRepo;
  late QualityFindingsRepository findingsRepo;
  late QualityRepairExecutor executor;

  setUp(() async {
    await setUpTestDatabase();
    // The executor queues a targeted rescan; keep it out of the test zone.
    QualityScanScheduler.enabled = false;
    diveRepo = DiveRepository();
    findingsRepo = QualityFindingsRepository();
    executor = QualityRepairExecutor();
  });
  tearDown(() {
    applyGlobalTestDefaults();
    return tearDownTestDatabase();
  });

  Future<QualityFinding> seedFindingForDive(String diveId) async {
    final finding = QualityFinding(
      id: qualityFindingId(diveId: diveId, detectorId: 'tank_assignment'),
      diveId: diveId,
      detectorId: 'tank_assignment',
      detectorVersion: 5,
      category: QualityCategory.tank,
      severity: QualitySeverity.warning,
      status: QualityStatus.open,
      createdAt: DateTime.utc(2026, 7, 17),
      updatedAt: DateTime.utc(2026, 7, 17),
    );
    await findingsRepo.applyScanResults(
      scopeDiveIds: {diveId},
      ranDetectorIds: {'tank_assignment'},
      produced: [finding],
    );
    return finding;
  }

  Future<QualityStatus> statusOf(String diveId) async =>
      (await findingsRepo.getFindings(diveId: diveId)).single.status;

  test('removeCopiedPressureSeries deletes the copy, undo restores it '
      '(#5608)', () async {
    final tankRepo = TankPressureRepository();
    await diveRepo.createDive(
      domain.Dive(
        id: 'd1',
        dateTime: DateTime.utc(2026, 7, 1),
        tanks: const [
          domain.DiveTank(id: 'dil', role: TankRole.diluent),
          domain.DiveTank(
            id: 'oxy',
            gasMix: domain.GasMix(o2: 100),
            role: TankRole.oxygenSupply,
          ),
        ],
      ),
    );
    final curve = [
      for (var i = 0; i < 12; i++) (timestamp: i * 10, pressure: 200.0 - i),
    ];
    await tankRepo.insertTankPressures('d1', {'dil': curve, 'oxy': curve});
    final finding = await seedFindingForDive('d1');

    final result = await executor.removeCopiedPressureSeries(
      diveId: 'd1',
      tankId: 'oxy',
      copyOfTankId: 'dil',
      findingId: finding.id,
    );

    expect(result.changed, isTrue);
    expect(await tankRepo.getPressuresForTank('d1', 'oxy'), isEmpty);
    expect(await tankRepo.getPressuresForTank('d1', 'dil'), hasLength(12));
    expect(await statusOf('d1'), QualityStatus.resolved);

    await result.undo!();
    expect(await tankRepo.getPressuresForTank('d1', 'oxy'), hasLength(12));
  });

  test('removeCopiedPressureSeries keeps a series of the cylinder\'s own '
      '(#5608)', () async {
    final tankRepo = TankPressureRepository();
    await diveRepo.createDive(
      domain.Dive(
        id: 'd1',
        dateTime: DateTime.utc(2026, 7, 1),
        tanks: const [
          domain.DiveTank(id: 'dil', role: TankRole.diluent),
          domain.DiveTank(
            id: 'oxy',
            gasMix: domain.GasMix(o2: 100),
            role: TankRole.oxygenSupply,
          ),
        ],
      ),
    );
    final curve = [
      for (var i = 0; i < 12; i++) (timestamp: i * 10, pressure: 200.0 - i),
    ];
    // The copy, and a later stretch the oxygen transmitter recorded itself.
    final own = [
      for (var i = 0; i < 12; i++)
        (timestamp: 600 + i * 10, pressure: 150.0 - i),
    ];
    await tankRepo.insertTankSeries('d1', [
      (tankId: 'dil', sourceId: null, computerId: null, samples: curve),
      (tankId: 'oxy', sourceId: null, computerId: null, samples: curve),
      (tankId: 'oxy', sourceId: null, computerId: null, samples: own),
    ]);
    final finding = await seedFindingForDive('d1');

    final result = await executor.removeCopiedPressureSeries(
      diveId: 'd1',
      tankId: 'oxy',
      copyOfTankId: 'dil',
      findingId: finding.id,
    );

    expect(result.changed, isTrue);
    expect(
      [
        for (final p in await tankRepo.getPressuresForTank('d1', 'oxy'))
          p.timestamp,
      ],
      [for (final p in own) p.timestamp],
    );
  });

  test('removeCopiedPressureSeries keeps a short series that only starts '
      'full like the other', () async {
    final tankRepo = TankPressureRepository();
    await diveRepo.createDive(
      domain.Dive(
        id: 'd1',
        dateTime: DateTime.utc(2026, 7, 1),
        tanks: const [
          domain.DiveTank(id: 'dil', role: TankRole.diluent),
          domain.DiveTank(
            id: 'oxy',
            gasMix: domain.GasMix(o2: 100),
            role: TankRole.oxygenSupply,
          ),
        ],
      ),
    );
    await tankRepo.insertTankPressures('d1', {
      'dil': [
        for (var i = 0; i < 12; i++) (timestamp: i * 10, pressure: 200.0 - i),
      ],
      // Three readings of the oxygen cylinder's own before its transmitter
      // dropped out: full, like the diluent at the start.
      'oxy': const [
        (timestamp: 0, pressure: 200.0),
        (timestamp: 10, pressure: 200.0),
        (timestamp: 20, pressure: 199.0),
      ],
    });
    final finding = await seedFindingForDive('d1');

    final result = await executor.removeCopiedPressureSeries(
      diveId: 'd1',
      tankId: 'oxy',
      copyOfTankId: 'dil',
      findingId: finding.id,
    );

    expect(result.changed, isFalse);
    expect(await tankRepo.getPressuresForTank('d1', 'oxy'), hasLength(3));
  });

  test('removeCopiedPressureSeries finds a copy of a source the merge '
      'passes over', () async {
    final tankRepo = TankPressureRepository();
    await diveRepo.createDive(
      domain.Dive(
        id: 'd1',
        dateTime: DateTime.utc(2026, 7, 1),
        tanks: const [
          domain.DiveTank(id: 'dil', role: TankRole.diluent),
          domain.DiveTank(
            id: 'oxy',
            gasMix: domain.GasMix(o2: 100),
            role: TankRole.oxygenSupply,
          ),
        ],
      ),
    );
    final db = DatabaseService.instance.database;
    for (final (id, primary) in const [('p', true), ('s', false)]) {
      await db
          .into(db.diveDataSources)
          .insert(
            DiveDataSourcesCompanion(
              id: Value(id),
              diveId: const Value('d1'),
              isPrimary: Value(primary),
              importedAt: Value(DateTime.utc(2026)),
              createdAt: Value(DateTime.utc(2026)),
            ),
          );
    }
    List<({int timestamp, double pressure})> curve(double start) => [
      for (var i = 0; i < 12; i++) (timestamp: i * 10, pressure: start - i),
    ];
    // Two computers read the diluent 6 bar apart; the secondary's series
    // was copied onto the oxygen cylinder.
    await tankRepo.insertTankSeries('d1', [
      (tankId: 'dil', sourceId: 'p', computerId: null, samples: curve(200)),
      (tankId: 'dil', sourceId: 's', computerId: null, samples: curve(194)),
      (tankId: 'oxy', sourceId: 's', computerId: null, samples: curve(194)),
    ]);
    final finding = await seedFindingForDive('d1');

    final result = await executor.removeCopiedPressureSeries(
      diveId: 'd1',
      tankId: 'oxy',
      copyOfTankId: 'dil',
      findingId: finding.id,
    );

    expect(result.changed, isTrue);
    expect(await tankRepo.getPressuresForTank('d1', 'oxy'), isEmpty);
  });

  // A tank edited since the scan (here the oxygen cylinder re-entered as a
  // second diluent) is no longer told apart from the other, so its series
  // may be its own and stays.
  test('removeCopiedPressureSeries leaves a pair the copy rule no longer '
      'tells apart', () async {
    final tankRepo = TankPressureRepository();
    await diveRepo.createDive(
      domain.Dive(
        id: 'd1',
        dateTime: DateTime.utc(2026, 7, 1),
        tanks: const [
          domain.DiveTank(id: 'dil', role: TankRole.diluent),
          domain.DiveTank(id: 'oxy', role: TankRole.diluent),
        ],
      ),
    );
    final curve = [
      for (var i = 0; i < 12; i++) (timestamp: i * 10, pressure: 200.0 - i),
    ];
    await tankRepo.insertTankPressures('d1', {'dil': curve, 'oxy': curve});
    final finding = await seedFindingForDive('d1');

    final result = await executor.removeCopiedPressureSeries(
      diveId: 'd1',
      tankId: 'oxy',
      copyOfTankId: 'dil',
      findingId: finding.id,
    );

    expect(result.changed, isFalse);
    expect(await tankRepo.getPressuresForTank('d1', 'oxy'), hasLength(12));
    expect(await statusOf('d1'), QualityStatus.open);
  });

  test('removeCopiedPressureSeries changes nothing on a cylinder without a '
      'series', () async {
    await diveRepo.createDive(
      domain.Dive(
        id: 'd1',
        dateTime: DateTime.utc(2026, 7, 1),
        tanks: const [domain.DiveTank(id: 'dil')],
      ),
    );
    final finding = await seedFindingForDive('d1');
    final result = await executor.removeCopiedPressureSeries(
      diveId: 'd1',
      tankId: 'dil',
      copyOfTankId: 'oxy',
      findingId: finding.id,
    );
    expect(result.changed, isFalse);
    expect(await statusOf('d1'), QualityStatus.open);
  });

  test('removeCopiedPressureSeries takes a copy off the other side of a '
      'sidemount pair and keeps its logged pressures (#5810)', () async {
    final tankRepo = TankPressureRepository();
    // Each side on its own computer and transmitter.
    for (final id in ['perdix', 'teric']) {
      await DiveComputerRepository().createComputer(
        DiveComputer.create(id: id, name: id),
      );
    }
    await diveRepo.createDive(
      domain.Dive(
        id: 'd1',
        dateTime: DateTime.utc(2026, 12, 14),
        tanks: const [
          domain.DiveTank(
            id: 'right',
            gasMix: domain.GasMix(o2: 33),
            role: TankRole.sidemountRight,
            computerId: 'perdix',
            transmitterSerial: '277194',
            startPressure: 205,
            endPressure: 74,
          ),
          domain.DiveTank(
            id: 'left',
            gasMix: domain.GasMix(o2: 33),
            role: TankRole.sidemountLeft,
            computerId: 'teric',
            transmitterSerial: '947127',
            startPressure: 205,
            endPressure: 95,
          ),
        ],
      ),
    );
    final curve = [
      for (var i = 0; i < 12; i++)
        (timestamp: i * 10, pressure: 205.0 - i * 10),
    ];
    await tankRepo.insertTankPressures('d1', {
      'right': curve,
      'left': [
        for (final p in curve)
          (timestamp: p.timestamp + 2, pressure: p.pressure),
      ],
    });
    final finding = await seedFindingForDive('d1');

    final result = await executor.removeCopiedPressureSeries(
      diveId: 'd1',
      tankId: 'left',
      copyOfTankId: 'right',
      findingId: finding.id,
    );

    expect(result.changed, isTrue);
    expect(await tankRepo.getPressuresForTank('d1', 'left'), isEmpty);
    expect(await tankRepo.getPressuresForTank('d1', 'right'), hasLength(12));
    final left = (await diveRepo.getDiveById(
      'd1',
    ))!.tanks.singleWhere((t) => t.id == 'left');
    expect((left.startPressure, left.endPressure), (205, 95));
  });

  test('removeCopiedPressureSeries keeps a second transmitter\'s own '
      'readings that only come close to the other\'s (#5810)', () async {
    final tankRepo = TankPressureRepository();
    for (final id in ['perdix', 'teric']) {
      await DiveComputerRepository().createComputer(
        DiveComputer.create(id: id, name: id),
      );
    }
    await diveRepo.createDive(
      domain.Dive(
        id: 'd1',
        dateTime: DateTime.utc(2026, 12, 14),
        tanks: const [
          domain.DiveTank(
            id: 'right',
            gasMix: domain.GasMix(o2: 33),
            role: TankRole.sidemountRight,
            computerId: 'perdix',
            transmitterSerial: '277194',
          ),
          domain.DiveTank(
            id: 'left',
            gasMix: domain.GasMix(o2: 33),
            role: TankRole.sidemountLeft,
            computerId: 'teric',
            transmitterSerial: '947127',
          ),
        ],
      ),
    );
    final curve = [
      for (var i = 0; i < 12; i++)
        (timestamp: i * 10, pressure: 205.0 - i * 10),
    ];
    // Its own transmitter, 1.5 bar from the right side throughout: close,
    // but no copy of it.
    await tankRepo.insertTankPressures('d1', {
      'right': curve,
      'left': [
        for (final p in curve)
          (timestamp: p.timestamp, pressure: p.pressure + 1.5),
      ],
    });
    final finding = await seedFindingForDive('d1');

    final result = await executor.removeCopiedPressureSeries(
      diveId: 'd1',
      tankId: 'left',
      copyOfTankId: 'right',
      findingId: finding.id,
    );

    expect(result.changed, isFalse);
    expect(await tankRepo.getPressuresForTank('d1', 'left'), hasLength(12));
  });

  test('removeCopiedPressureSeries keeps two transmitters\' flat readings, '
      'which the finding would not report (#5810)', () async {
    final tankRepo = TankPressureRepository();
    for (final id in ['perdix', 'teric']) {
      await DiveComputerRepository().createComputer(
        DiveComputer.create(id: id, name: id),
      );
    }
    await diveRepo.createDive(
      domain.Dive(
        id: 'd1',
        dateTime: DateTime.utc(2026, 12, 14),
        tanks: const [
          domain.DiveTank(
            id: 'ean50',
            gasMix: domain.GasMix(o2: 50),
            role: TankRole.deco,
            computerId: 'perdix',
            transmitterSerial: '101',
          ),
          domain.DiveTank(
            id: 'oxygen',
            gasMix: domain.GasMix(o2: 100),
            role: TankRole.deco,
            computerId: 'teric',
            transmitterSerial: '102',
          ),
        ],
      ),
    );
    // Both bottles carried full and never breathed.
    final flat = [
      for (var i = 0; i < 12; i++) (timestamp: i * 10, pressure: 200.0),
    ];
    await tankRepo.insertTankPressures('d1', {'ean50': flat, 'oxygen': flat});
    final finding = await seedFindingForDive('d1');

    final result = await executor.removeCopiedPressureSeries(
      diveId: 'd1',
      tankId: 'oxygen',
      copyOfTankId: 'ean50',
      findingId: finding.id,
    );

    expect(result.changed, isFalse);
    expect(await tankRepo.getPressuresForTank('d1', 'oxygen'), hasLength(12));
  });
}
