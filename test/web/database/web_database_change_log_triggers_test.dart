@TestOn('browser')
library;

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/background_database_connection.dart';
import 'package:submersion/core/database/change_log/change_log_trigger_sql.dart';
import 'package:submersion/core/database/database.dart';

import '../web_test_assets.dart';

/// Every change log trigger must compile inside the browser's sqlite3.wasm,
/// whose stack is about 64 KiB. SQLite compiles a table's triggers when a
/// statement that fires them is prepared, recursing once per UNION ALL arm,
/// and an overflow does not trap: it overwrites SQLite's own globals, so the
/// failure surfaces later as an out-of-bounds malloc and every call after
/// it fails too. The 241-column `diver_settings` delete trigger did exactly
/// that when adopting a replaced library cleared the table. A native build
/// has a stack of megabytes, so only this suite can catch the shape.
void main() {
  const path = '/opfs/Submersion/change-log-triggers-test.db';
  const timeout = Duration(seconds: 15);

  final previousAssetBase = BackgroundDatabaseConnection.assetBase;
  setUpAll(() {
    BackgroundDatabaseConnection.assetBase = kWebTestAssetBase;
  });
  tearDownAll(() {
    BackgroundDatabaseConnection.assetBase = previousAssetBase;
  });

  test('every logged table can be updated and cleared', () async {
    final connection = await BackgroundDatabaseConnection.open(path);
    final db = AppDatabase(connection.connection);
    addTearDown(db.close);

    final tables = await db
        .customSelect(
          "SELECT DISTINCT tbl_name AS t FROM sqlite_master "
          "WHERE type = 'trigger' "
          'AND substr(name, 1, ${kChangeLogTriggerPrefix.length}) = ? '
          'ORDER BY tbl_name',
          variables: const [Variable<String>(kChangeLogTriggerPrefix)],
        )
        .get()
        .timeout(timeout);
    expect(tables, isNotEmpty, reason: 'the change log is installed');

    for (final row in tables) {
      final table = row.read<String>('t');
      final column = await db
          .customSelect("SELECT name FROM pragma_table_info('$table') LIMIT 1")
          .getSingle()
          .timeout(timeout);
      final name = column.read<String>('name');
      // Preparing each statement compiles that action's trigger; the table
      // is empty, so nothing else runs. A follow-up read shows the engine
      // is still whole after both.
      try {
        await db
            .customStatement('UPDATE "$table" SET "$name" = "$name"')
            .timeout(timeout);
        await db.customStatement('DELETE FROM "$table"').timeout(timeout);
        await db
            .customSelect("SELECT printf('%0500d', 1) AS p")
            .getSingle()
            .timeout(timeout);
      } catch (error) {
        fail('$table: $error');
      }
    }
  });
}
