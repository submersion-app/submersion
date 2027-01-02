import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite3;

import 'package:submersion/core/database/database.dart';

/// Schema v846: dive_plans stores the ICD advisory settings captured when a
/// plan is created, so saved plans remain reproducible after global settings
/// change.
void main() {
  NativeDatabase dbAt(int version) => NativeDatabase.memory(
    setup: (rawDb) {
      rawDb.execute('PRAGMA user_version = $version');
      rawDb.execute('CREATE TABLE dive_plans (id TEXT NOT NULL PRIMARY KEY)');
    },
  );

  test('v846 is in the migration ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(846));
    expect(AppDatabase.migrationVersions, contains(846));
    expect(
      AppDatabase.migrationStepCount(845),
      AppDatabase.migrationStepCount(846) + 1,
    );
  });

  test('is additive and does not move the compatibility floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(846));
  });

  test('upgrading from v840 adds nullable plan ICD settings', () async {
    final db = AppDatabase(dbAt(840));
    addTearDown(db.close);
    await db.customStatement("INSERT INTO dive_plans (id) VALUES ('p1')");
    final row = await db
        .customSelect(
          'SELECT icd_warnings_enabled, icd_nitrogen_rise_limit_bar '
          'FROM dive_plans',
        )
        .getSingle();
    expect(row.read<bool?>('icd_warnings_enabled'), isNull);
    expect(row.read<double?>('icd_nitrogen_rise_limit_bar'), isNull);
    final columns =
        (await db.customSelect("PRAGMA table_info('dive_plans')").get())
            .map((column) => column.read<String>('name'))
            .toSet();
    expect(columns, contains('icd_warnings_enabled'));
    expect(columns, contains('icd_nitrogen_rise_limit_bar'));
  });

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

  test('a real v840 file upgrade preserves data and persists v846', () async {
    final directory = Directory.systemTemp.createTempSync('v846_icd_plan');
    addTearDown(() => directory.deleteSync(recursive: true));
    final path = p.join(directory.path, 'plan.sqlite');
    final db = AppDatabase(
      NativeDatabase(
        File(path),
        setup: (rawDb) {
          rawDb.execute('PRAGMA user_version = 840');
          rawDb.execute(
            'CREATE TABLE dive_plans (id TEXT NOT NULL PRIMARY KEY)',
          );
          rawDb.execute("INSERT INTO dive_plans (id) VALUES ('p1')");
        },
      ),
    );

    final row = await db.customSelect('SELECT id FROM dive_plans').getSingle();
    expect(row.read<String>('id'), 'p1');
    await db.close();

    final reopened = sqlite3.sqlite3.open(path);
    addTearDown(reopened.close);
    expect(reopened.select('PRAGMA user_version').single.values.single, 846);

    final after = AppDatabase(NativeDatabase(File(path)));
    addTearDown(after.close);
    final preserved = await after
        .customSelect('SELECT id FROM dive_plans')
        .getSingle();
    expect(preserved.read<String>('id'), 'p1');
  });
}
