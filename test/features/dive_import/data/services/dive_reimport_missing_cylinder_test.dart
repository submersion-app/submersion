import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_import/data/services/dive_reimport_service.dart';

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

  test('a dive stored without a cylinder gains the one the file has', () async {
    await DiveReimportService(db: db).applyReimport(
      diveId: diveId,
      diveData: {
        'tanks': [
          {'startPressure': null, 'endPressure': null},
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

    final tank = await db.select(db.diveTanks).getSingle();
    expect(tank.diveId, diveId);
    expect(tank.startPressure, 200.0);
    expect(tank.endPressure, 90.0);
  });
}
