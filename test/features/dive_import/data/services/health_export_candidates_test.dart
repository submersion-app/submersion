import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_import/data/services/health_export_candidates.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory(setup: registerAppSqlFunctions));
    await db.customSelect('SELECT 1').get();
    for (final id in ['a', 'b']) {
      await db
          .into(db.divers)
          .insert(
            DiversCompanion.insert(
              id: id,
              name: id,
              createdAt: 1,
              updatedAt: 1,
            ),
          );
    }
  });

  tearDown(() => db.close());

  Future<void> addDive(
    String id, {
    String diverId = 'a',
    DateTime? at,
    bool planned = false,
    bool draft = false,
    String? importSource,
    int updatedAt = 10,
  }) => db
      .into(db.dives)
      .insert(
        DivesCompanion.insert(
          id: id,
          diverId: Value(diverId),
          diveDateTime: (at ?? DateTime.utc(2024, 6, 2)).millisecondsSinceEpoch,
          isPlanned: Value(planned),
          isDraft: Value(draft),
          importSource: Value(importSource),
          createdAt: 1,
          updatedAt: updatedAt,
        ),
      );

  test('lists the diver\'s dives Health may hold, oldest first', () async {
    await addDive('late', at: DateTime.utc(2024, 6, 3), updatedAt: 30);
    await addDive('early', at: DateTime.utc(2024, 6, 2), updatedAt: 20);
    await addDive('before', at: DateTime.utc(2024, 5, 31));
    await addDive('other', diverId: 'b');
    await addDive('planned', planned: true);
    await addDive('draft', draft: true);
    await addDive('watch', importSource: 'appleWatch');
    await addDive(
      'garmin',
      importSource: 'garmin',
      at: DateTime.utc(2024, 6, 4),
    );

    final candidates = await readHealthExportCandidates(
      db,
      diverId: 'a',
      since: DateTime.utc(2024, 6, 1),
    );

    expect(candidates, [
      (id: 'early', syncVersion: 20),
      (id: 'late', syncVersion: 30),
      (id: 'garmin', syncVersion: 10),
    ]);
  });

  test('tells which dives are still in the log', () async {
    await addDive('kept');

    expect(await readExistingDiveIds(db, ['kept', 'gone']), {'kept'});
  });
}
