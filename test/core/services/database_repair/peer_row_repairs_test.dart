import 'package:drift/drift.dart' show ApplyInterceptor;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_repair/peer_row_repairs.dart';
import 'package:submersion/core/services/database_service.dart';

import '../../../helpers/statement_counter.dart';
import '../../../helpers/test_database.dart';
import 'repair_example_rows.dart';

/// The repairs that run after a sync, shared with Repair database (issue
/// #6053).
void main() {
  late AppDatabase db;
  late StatementCounter statements;

  setUp(() async {
    statements = StatementCounter();
    db = AppDatabase(
      NativeDatabase.memory(
        setup: registerAppSqlFunctions,
      ).interceptWith(statements),
    );
    DatabaseService.instance.setTestDatabase(db);
    await insertWrongDiveDetails(db);
  });
  tearDown(tearDownTestDatabase);

  Future<Object?> value(String sql) async =>
      (await db.customSelect(sql).getSingle()).data.values.single;

  test('with no dives named it corrects the whole library', () async {
    final result = await runPeerRowRepairs(db, SyncRepository());

    expect(result.failures, isEmpty);
    expect(result.corrected, 4);
    expect(await value(combinedOtu), 30);
    expect(await value(startOfMovedDive), kEntryOfMovedDive);
    expect(await value(durationOfSource), 3600);
    expect(await value(lastServiceDate), 2000);

    final again = await runPeerRowRepairs(db, SyncRepository());
    expect(again.corrected, 0);
    expect(again.failures, isEmpty);
  });

  test('dives not named are left alone', () async {
    final result = await runPeerRowRepairs(
      db,
      SyncRepository(),
      diveIds: const ['moved'],
    );

    // The service date is not a dive's, so it is always looked at.
    expect(result.corrected, 2);
    expect(await value(startOfMovedDive), kEntryOfMovedDive);
    expect(await value(combinedOtu), 10);
  });

  test('cylinder names are looked at only when asked', () async {
    await insertLabelNamedTank(db);

    await runPeerRowRepairs(db, SyncRepository());
    expect(await value(nameOfLabelledTank), 'Left');

    var asked = 0;
    final result = await runPeerRowRepairs(
      db,
      SyncRepository(),
      clearTankLabels: () async => ++asked,
    );
    expect(result.corrected, 1);
  });

  test('a repair that fails is reported and the others still run', () async {
    statements.failOn = 'UPDATE dive_data_sources SET duration';

    final result = await runPeerRowRepairs(db, SyncRepository());

    expect(result.failures, hasLength(1));
    expect(result.corrected, 3);
    expect(await value(lastServiceDate), 2000);
  });
}
