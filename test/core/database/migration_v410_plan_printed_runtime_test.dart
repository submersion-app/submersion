import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v410: dive_plans gain a nullable summary_printed_runtime_minutes
/// column (issue #5240), the runtime the plan's own table prints, which the
/// saved plans lists show. Null means not stored yet, and the lists then
/// round the total, so no existing plan is rewritten. The sync floor rises
/// to 410.
void main() {
  NativeDatabase dbAt(int version) => NativeDatabase.memory(
    setup: (rawDb) {
      rawDb.execute('PRAGMA user_version = $version');
      rawDb.execute(
        'CREATE TABLE dive_plans (id TEXT NOT NULL PRIMARY KEY, '
        'name TEXT NOT NULL, summary_runtime_seconds INTEGER, '
        'created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL)',
      );
      rawDb.execute(
        'INSERT INTO dive_plans '
        '(id, name, summary_runtime_seconds, created_at, updated_at) '
        "VALUES ('p1', 'Reef', 666, 1, 1)",
      );
    },
  );

  test('v410 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(410));
    expect(AppDatabase.migrationVersions, contains(410));
    expect(
      AppDatabase.migrationStepCount(409),
      AppDatabase.migrationStepCount(410) + 1,
    );
  });

  test('the column raises the sync floor to 410', () {
    expect(
      AppDatabase.minimumCompatibleSchemaVersion,
      greaterThanOrEqualTo(410),
    );
  });

  test('upgrading from v409 keeps every plan, with none stored', () async {
    final db = AppDatabase(dbAt(409));
    addTearDown(db.close);
    final rows = await db
        .customSelect(
          'SELECT summary_runtime_seconds, summary_printed_runtime_minutes '
          'FROM dive_plans',
        )
        .get();
    expect(rows.single.read<int?>('summary_printed_runtime_minutes'), isNull);
    expect(rows.single.read<int>('summary_runtime_seconds'), 666);
  });

  test('beforeOpen heals a database already at v410 that lacks it', () async {
    final db = AppDatabase(dbAt(410));
    addTearDown(db.close);
    final columns =
        (await db.customSelect("PRAGMA table_info('dive_plans')").get())
            .map((c) => c.read<String>('name'))
            .toSet();
    expect(columns, contains('summary_printed_runtime_minutes'));
  });
}
