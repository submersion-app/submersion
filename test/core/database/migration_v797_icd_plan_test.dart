import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v797: dive_plans stores the ICD advisory settings captured when a
/// plan is created, so saved plans remain reproducible after global settings
/// change.
void main() {
  NativeDatabase dbAt(int version) => NativeDatabase.memory(
    setup: (rawDb) {
      rawDb.execute('PRAGMA user_version = $version');
      rawDb.execute('CREATE TABLE dive_plans (id TEXT NOT NULL PRIMARY KEY)');
    },
  );

  test('v797 is in the migration ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(797));
    expect(AppDatabase.migrationVersions, contains(797));
    expect(
      AppDatabase.migrationStepCount(796),
      AppDatabase.migrationStepCount(797) + 1,
    );
  });

  test(
    'upgrading from v796 adds the plan ICD settings with defaults',
    () async {
      final db = AppDatabase(dbAt(796));
      addTearDown(db.close);
      await db.customStatement("INSERT INTO dive_plans (id) VALUES ('p1')");
      final row = await db
          .customSelect(
            'SELECT icd_warnings_enabled, icd_nitrogen_rise_limit_bar '
            'FROM dive_plans',
          )
          .getSingle();
      expect(row.read<int>('icd_warnings_enabled'), 1);
      expect(
        row.read<double>('icd_nitrogen_rise_limit_bar'),
        closeTo(0.5, 0.001),
      );
      final columns =
          (await db.customSelect("PRAGMA table_info('dive_plans')").get())
              .map((column) => column.read<String>('name'))
              .toSet();
      expect(columns, contains('icd_warnings_enabled'));
      expect(columns, contains('icd_nitrogen_rise_limit_bar'));
    },
  );

  test('beforeOpen heals a current-version plan missing the columns', () async {
    final db = AppDatabase(dbAt(AppDatabase.currentSchemaVersion));
    addTearDown(db.close);
    final columns =
        (await db.customSelect("PRAGMA table_info('dive_plans')").get())
            .map((column) => column.read<String>('name'))
            .toSet();
    expect(columns, contains('icd_warnings_enabled'));
    expect(columns, contains('icd_nitrogen_rise_limit_bar'));
  });
}
