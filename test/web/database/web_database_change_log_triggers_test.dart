@TestOn('browser')
library;

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/background_database_connection.dart';
import 'package:submersion/core/database/change_log/change_log_policy.dart';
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

  test('the trigger shape holds at half SQLite\'s column limit', () async {
    // Headroom: the real tables stop at about 240 columns, and a UNION ALL
    // broke near 220. A thousand columns, with rows that really fire the
    // triggers, shows the shape does not grow with width.
    final connection = await BackgroundDatabaseConnection.open(path);
    final db = AppDatabase(connection.connection);
    addTearDown(db.close);

    const table = 'change_log_wide_probe';
    final columns = ['id', for (var i = 0; i < 1000; i++) 'col_$i'];
    await db.customStatement('DROP TABLE IF EXISTS "$table"');
    await db.customStatement(
      'CREATE TABLE "$table" (${['"id" TEXT PRIMARY KEY', for (final c in columns.skip(1)) '"$c" TEXT'].join(', ')})',
    );
    final triggers = buildChangeLogTriggers(
      ChangeLogTableSpec(table: table, keyColumns: ['id'], columns: columns),
      ChangeLogClass.tracked,
      schemaVersion: AppDatabase.currentSchemaVersion,
    );
    expect(triggers, hasLength(3));

    try {
      for (final trigger in triggers) {
        await db.customStatement(trigger).timeout(timeout);
      }
      await db
          .customStatement(
            'INSERT INTO "$table" ("id", "col_0", "col_999") '
            "VALUES ('row', 'a', 'b')",
          )
          .timeout(timeout);
      await db
          .customStatement(
            'UPDATE "$table" SET "col_500" = \'c\' WHERE "id" = \'row\'',
          )
          .timeout(timeout);
      await db.customStatement('DELETE FROM "$table"').timeout(timeout);
      final logged = await db
          .customSelect(
            'SELECT f.column_name AS c FROM change_log_fields f '
            'JOIN change_log_events e ON e.id = f.event_id '
            "WHERE e.table_name = '$table' AND e.action = 'D'",
          )
          .get()
          .timeout(timeout);
      expect(
        {for (final r in logged) r.read<String>('c')},
        {'id', 'col_0', 'col_500', 'col_999'},
      );
    } catch (error) {
      fail('$table: $error');
    } finally {
      await db.customStatement('DROP TABLE IF EXISTS "$table"');
    }
  });
}
