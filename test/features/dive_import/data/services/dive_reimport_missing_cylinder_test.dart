import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_import/data/services/dive_reimport_service.dart';
import 'package:submersion/features/dive_log/data/repositories/tank_pressure_repository.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';

import '../../../../helpers/test_database.dart';

/// A dive imported while the parser dropped its cylinder (issue #6188) gets
/// the cylinder, its pressures and its readings from a resync.
void main() {
  late AppDatabase db;
  const diveId = 'dive-1';

  setUp(() async {
    db = await setUpTestDatabase();
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: diveId,
            diveDateTime: 1000,
            createdAt: 1000,
            updatedAt: 1000,
          ),
        );
  });

  tearDown(tearDownTestDatabase);

  /// Resyncs from a file listing one cylinder, on [gas] and with no
  /// pressures, whose readings run from 200 to 90 bar.
  Future<DiveTank> resync({GasMix gas = const GasMix(o2: 32)}) async {
    await DiveReimportService(db: db).applyReimport(
      diveId: diveId,
      diveData: {
        'tanks': [
          {'startPressure': null, 'endPressure': null, 'gasMix': gas},
        ],
        'profile': [
          for (final (t, bar) in [(0, 200.0), (600, 150.0), (1200, 90.0)])
            {
              'timestamp': t,
              'depth': 10.0,
              'allTankPressures': [
                {'tankIndex': 0, 'pressure': bar},
              ],
            },
        ],
      },
      now: DateTime(2026, 12, 26),
    );
    return db.select(db.diveTanks).getSingle();
  }

  Future<void> storeTank({double? start, double? end}) => db
      .into(db.diveTanks)
      .insert(
        DiveTanksCompanion.insert(
          id: 'tank-a',
          diveId: diveId,
          startPressure: Value(start),
          endPressure: Value(end),
          o2Percent: const Value(21),
        ),
      );

  test('a dive stored without a cylinder gains the one the file has', () async {
    final tank = await resync();

    expect(tank.diveId, diveId);
    expect(tank.startPressure, 200.0);
    expect(tank.endPressure, 90.0);
  });

  test('a stored cylinder without pressures gains them', () async {
    await storeTank();

    final tank = await resync();

    expect(tank.id, 'tank-a');
    expect(tank.startPressure, 200.0);
    expect(tank.endPressure, 90.0);
  });

  test('typed pressures the file does not report stay, and the cylinder is '
      'still recognised', () async {
    await storeTank(start: 230, end: 55);

    final tank = await resync();

    expect(tank.id, 'tank-a');
    expect(tank.startPressure, 230.0);
    expect(tank.endPressure, 55.0);
    expect(tank.o2Percent, 32.0);
    expect(await db.select(db.tankPressureSeries).get(), hasLength(1));
  });

  /// Resyncs from a file listing [tanks], each with the curve in [curves] at
  /// its position, and returns the stored cylinders by the first and last
  /// reading of the curve each ended up with.
  Future<Map<String, (double, double)>> resyncCurves({
    required List<Map<String, dynamic>> tanks,
    required List<(double, double)> curves,
  }) async {
    await DiveReimportService(db: db).applyReimport(
      diveId: diveId,
      diveData: {
        'tanks': tanks,
        'profile': [
          for (final (t, part) in [(0, 0.0), (600, 0.5), (1200, 1.0)])
            {
              'timestamp': t,
              'depth': 10.0,
              'allTankPressures': [
                for (final (i, (first, last)) in curves.indexed)
                  {'tankIndex': i, 'pressure': first - (first - last) * part},
              ],
            },
        ],
      },
      now: DateTime(2026, 12, 26),
    );
    final byTank = await TankPressureRepository(
      database: db,
    ).getTankPressuresForDive(diveId);
    return {
      for (final MapEntry(key: id, value: points) in byTank.entries)
        id: (points.first.pressure, points.last.pressure),
    };
  }

  Future<void> storeNamed(String id, int order, double start) => db
      .into(db.diveTanks)
      .insert(
        DiveTanksCompanion.insert(
          id: id,
          diveId: diveId,
          tankOrder: Value(order),
          startPressure: Value(start),
        ),
      );

  test('a cylinder older imports dropped is added beside the stored one, not '
      'taken for one the diver removed', () async {
    await storeNamed('t2', 0, 180);

    final curves = await resyncCurves(
      tanks: [
        {
          'startPressure': 200.0,
          'endPressure': 70.0,
          droppedByOlderImportsKey: true,
        },
        {'startPressure': 180.0, 'endPressure': 80.0},
      ],
      curves: [(200, 70), (180, 80)],
    );

    expect(curves['t2'], (180.0, 80.0));
    expect(curves.values, containsAll([(200.0, 70.0), (180.0, 80.0)]));
    final record = await RemovedCylinders.read(db, diveId);
    expect(record.removed, isEmpty);
    expect(record.isReconciled(null), isTrue);
  });

  test('a cylinder older imports dropped stays out once the diver removed '
      'it', () async {
    await storeNamed('t2', 0, 180);
    await (db.update(db.dives)..where((t) => t.id.equals(diveId))).write(
      DivesCompanion(
        removedCylinders: Value(
          const RemovedCylinders(
            removed: [RemovedCylinder(tankOrder: 0, startPressure: 200)],
          ).encode(),
        ),
      ),
    );

    await resyncCurves(
      tanks: [
        {'startPressure': 200.0, droppedByOlderImportsKey: true},
        {'startPressure': 180.0},
      ],
      curves: [(200, 70), (180, 80)],
    );

    expect(await db.select(db.diveTanks).get(), hasLength(1));
  });

  for (final (name, orders) in [
    ('without an order', [null, null]),
    ('with an order', [0, 1]),
  ]) {
    test('cylinders the file gives no start keep their own curves after the '
        'diver reorders them, $name', () async {
      // Imported as T1 (200) then T2 (180); the diver put T2 first.
      await storeNamed('t2', 0, 180);
      await storeNamed('t1', 1, 200);

      final curves = await resyncCurves(
        tanks: [
          for (final order in orders)
            {'startPressure': null, 'endPressure': null, 'order': ?order},
        ],
        curves: [(200, 70), (180, 80)],
      );

      expect(curves, {'t1': (200.0, 70.0), 't2': (180.0, 80.0)});
    });
  }
}
