import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_import/data/services/dive_reimport_service.dart';
import 'package:submersion/features/dive_log/data/services/cylinder_hand_set_fields.dart';

import '../../../../helpers/test_database.dart';

/// A resync applies the "Tank pressure at surfacing" preference as the import
/// does (issue #5519): with it on, a cylinder's end pressure is the reading
/// taken when the diver surfaced, not the last reading of the post-surfacing
/// tail the file reports; with it off, the file's end pressure stands.
void main() {
  late AppDatabase db;
  const diveId = 'dive-1';
  final now = DateTime(2026, 12, 8);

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
    // As the import stored it with the preference on: 100 bar at surfacing.
    await db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion.insert(
            id: 'tank-a',
            diveId: diveId,
            tankOrder: const Value(0),
            startPressure: const Value(200),
            endPressure: const Value(100),
          ),
        );
  });

  tearDown(tearDownTestDatabase);

  /// A 10 m dive that surfaces at 100 bar, then a surface tail that keeps
  /// recording while the cylinder bleeds down to 70 bar. The file's end
  /// pressure is that last tail reading.
  final fileData = <String, dynamic>{
    'tanks': [
      {'order': 0, 'startPressure': 200.0, 'endPressure': 70.0},
    ],
    'profile': [
      for (final (t, depth, bar) in [
        (0, 10.0, 200.0),
        (600, 10.0, 150.0),
        (1200, 10.0, 100.0),
        (1260, 0.0, 85.0),
        (1320, 0.0, 70.0),
      ])
        {
          'timestamp': t,
          'depth': depth,
          'allTankPressures': [
            {'tankIndex': 0, 'pressure': bar},
          ],
        },
    ],
  };

  Future<DiveTank> tankA() => (db.select(
    db.diveTanks,
  )..where((t) => t.id.equals('tank-a'))).getSingle();

  test(
    'with the preference on, the end pressure is the surfacing reading',
    () async {
      await DiveReimportService(
        db: db,
        trimTankPressureAtSurfacing: true,
      ).applyReimport(diveId: diveId, diveData: fileData, now: now);

      expect((await tankA()).endPressure, 100.0);
    },
  );

  test('the preference is on unless the caller says otherwise', () async {
    await DiveReimportService(
      db: db,
    ).applyReimport(diveId: diveId, diveData: fileData, now: now);

    expect((await tankA()).endPressure, 100.0);
  });

  test('with the preference off, the file\'s end pressure stands', () async {
    await DiveReimportService(
      db: db,
      trimTankPressureAtSurfacing: false,
    ).applyReimport(diveId: diveId, diveData: fileData, now: now);

    expect((await tankA()).endPressure, 70.0);
  });

  test(
    'the hand-set review offers the end pressure the resync writes',
    () async {
      await (db.update(
        db.diveTanks,
      )..where((t) => t.id.equals('tank-a'))).write(
        const DiveTanksCompanion(
          endPressure: Value(60),
          handSetFields: Value('["endPressure"]'),
        ),
      );

      final changes = await DiveReimportService(
        db: db,
        trimTankPressureAtSurfacing: true,
      ).previewHandSetChanges(diveId: diveId, diveData: fileData);

      expect(
        [
          for (final c in changes.cast<CylinderHandSetChange>())
            (c.field, c.storedValue, c.parsedValue),
        ],
        [(CylinderHandSetField.endPressure, 60.0, 100.0)],
      );
    },
  );
}
