import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart'
    hide Dive, DiveTank, Diver;
import 'package:submersion/features/dive_computer/data/services/planned_dive_fill_service.dart';
import 'package:submersion/features/dive_computer/domain/entities/downloaded_dive.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/starter_cylinder_store.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/settings/data/repositories/diver_settings_repository.dart';

import '../../../../helpers/test_database.dart';

/// A planned dive filled from a download drops the new-dive form's default
/// cylinder when the computer recorded no gas for it, and keeps every
/// cylinder the diver planned (issue #5798).
void main() {
  late AppDatabase db;
  late DiveRepository dives;
  late String diverId;
  const computerId = 'computer-1';

  setUp(() async {
    db = await setUpTestDatabase();
    dives = DiveRepository();
    diverId = (await DiverRepository().createDiver(
      Diver(
        id: '',
        name: 'Planner',
        isDefault: true,
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    )).id;
    await DiverSettingsRepository().getOrCreateSettingsForDiver(diverId);
    final now = DateTime.now().millisecondsSinceEpoch;
    await db
        .into(db.diveComputers)
        .insert(
          DiveComputersCompanion(
            id: const Value(computerId),
            name: const Value('Perdix'),
            manufacturer: const Value('Shearwater'),
            model: const Value('Perdix'),
            serialNumber: const Value('SN-1'),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
  });

  tearDown(tearDownTestDatabase);

  // A CCR dive: EAN50 bailout, trimix diluent, oxygen logged as 99%.
  DownloadedDive download() => DownloadedDive(
    startTime: DateTime(2026, 6, 1, 9, 3),
    durationSeconds: 3600,
    maxDepth: 45,
    avgDepth: 25,
    profile: [
      for (var t = 0; t <= 3600; t += 60)
        ProfileSample(timeSeconds: t, depth: t < 3000 ? 40 : 6),
    ],
    tanks: const [
      DownloadedTank(index: 0, o2Percent: 50),
      DownloadedTank(index: 1, o2Percent: 18, hePercent: 49),
      DownloadedTank(index: 2, o2Percent: 99),
    ],
    events: const [],
    rawFingerprint: Uint8List.fromList([5, 7, 9]),
  );

  Future<Dive> plannedDive(List<DiveTank> tanks) => dives.createPlannedDive(
    Dive(
      id: '',
      diverId: diverId,
      dateTime: DateTime(2026, 6, 1, 9),
      tanks: tanks,
    ),
  );

  Future<List<(double, double)>> storedGases(String diveId) async => [
    for (final t
        in await (db.select(db.diveTanks)
              ..where((t) => t.diveId.equals(diveId))
              ..orderBy([(t) => OrderingTerm.asc(t.tankOrder)]))
            .get())
      (t.o2Percent, t.hePercent),
  ];

  test('the untouched default cylinder goes, the diver\'s oxygen takes '
      'the 99% reading', () async {
    final starter = (await readStarterCylinder(diverId))!;
    final planned = await plannedDive([
      DiveTank(
        id: '',
        volume: starter.volume,
        workingPressure: starter.workingPressure,
        material: starter.material,
        presetName: starter.presetName,
        startPressure: starter.startPressure,
        endPressure: 50,
      ),
      const DiveTank(
        id: '',
        gasMix: GasMix(o2: 100),
        volume: 3,
        role: TankRole.oxygenSupply,
        order: 1,
      ),
    ]);

    await PlannedDiveFillService().fill(
      targetDiveId: planned.id,
      dive: download(),
      computerId: computerId,
    );

    expect(await storedGases(planned.id), [
      (100.0, 0.0),
      (50.0, 0.0),
      (18.0, 49.0),
    ]);
  });

  test('the computer\'s cylinders follow the kept ones in order', () async {
    final starter = (await readStarterCylinder(diverId))!;
    final planned = await plannedDive([
      DiveTank(
        id: '',
        volume: starter.volume,
        workingPressure: starter.workingPressure,
        material: starter.material,
        presetName: starter.presetName,
        startPressure: starter.startPressure,
        endPressure: 50,
      ),
      const DiveTank(
        id: '',
        gasMix: GasMix(o2: 100),
        volume: 3,
        role: TankRole.oxygenSupply,
        order: 1,
      ),
    ]);

    await PlannedDiveFillService().fill(
      targetDiveId: planned.id,
      dive: download(),
      computerId: computerId,
    );

    final orders = [
      for (final t in await (db.select(
        db.diveTanks,
      )..where((t) => t.diveId.equals(planned.id))).get())
        t.tankOrder,
    ];
    expect(orders.toSet(), hasLength(orders.length));
  });

  test('a planned cylinder the computer did not record stays', () async {
    final planned = await plannedDive(const [
      DiveTank(id: '', gasMix: GasMix(o2: 32), volume: 12),
    ]);

    await PlannedDiveFillService().fill(
      targetDiveId: planned.id,
      dive: download(),
      computerId: computerId,
    );

    expect(await storedGases(planned.id), contains((32.0, 0.0)));
  });
}
