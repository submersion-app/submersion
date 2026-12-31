import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_import/data/services/dive_reimport_service.dart';

import '../../../../helpers/test_database.dart';

/// A resync stores no cylinder data on a surface supply hose (issue #5753),
/// whether the row was the diver's hose or the file brings one.
void main() {
  late AppDatabase db;
  late DiveReimportService service;
  const diveId = 'dive-1';

  setUp(() async {
    db = await setUpTestDatabase();
    service = DiveReimportService(db: db);
    await db.customStatement(
      "INSERT INTO divers (id, name, created_at, updated_at) "
      "VALUES ('diver1', 'A', 1, 1)",
    );
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: diveId,
            diveDateTime: 1000,
            createdAt: 1000,
            updatedAt: 1000,
          ).copyWith(diverId: const Value('diver1')),
        );
  });

  tearDown(tearDownTestDatabase);

  Future<void> resync(List<Map<String, dynamic>> tanks) =>
      service.applyReimport(
        diveId: diveId,
        diveData: {'tanks': tanks},
        now: DateTime(2026, 12, 19),
      );

  Future<DiveTank> at(int order) => (db.select(
    db.diveTanks,
  )..where((t) => t.tankOrder.equals(order))).getSingle();

  test('a stored hose takes no pressures from the file', () async {
    await db
        .into(db.diveTanks)
        .insert(
          DiveTanksCompanion.insert(
            id: 'hose',
            diveId: diveId,
            tankOrder: const Value(0),
            tankRole: const Value('surfaceSupply'),
          ),
        );

    await resync([
      {'order': 0, 'startPressure': 200.0, 'endPressure': 150.0},
    ]);

    final hose = await at(0);
    expect(hose.tankRole, 'surfaceSupply');
    expect(hose.startPressure, isNull);
    expect(hose.endPressure, isNull);
  });

  test('a hose the file brings is stored empty', () async {
    // A dive with no stored cylinder takes the file's as they are.
    await resync([
      {
        'order': 0,
        'role': 'surfaceSupply',
        'volume': 12.0,
        'startPressure': 200.0,
        'endPressure': 180.0,
      },
    ]);

    final hose = await at(0);
    expect(hose.tankRole, 'surfaceSupply');
    expect(hose.volume, isNull);
    expect(hose.startPressure, isNull);
    expect(hose.endPressure, isNull);
  });
}
