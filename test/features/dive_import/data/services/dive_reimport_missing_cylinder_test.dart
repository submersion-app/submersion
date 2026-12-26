import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_import/data/services/dive_reimport_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart'
    show GasMix;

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
}
