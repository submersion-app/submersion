import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';

/// Schema v790: diver_settings.show_modeled_buoyancy (issue #6320), whether a
/// dive's page shows the modeled buoyancy. Defaulted on, no backfill.
void main() {
  /// A database holding one diver's settings without the column, stamped at
  /// [version] and reopened.
  Future<AppDatabase> reopenedFrom(int version) async {
    final dir = Directory.systemTemp.createTempSync('v790_buoyancy');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File(p.join(dir.path, 'submersion.db'));
    AppDatabase open() =>
        AppDatabase(NativeDatabase(file, setup: registerAppSqlFunctions));

    final old = open();
    addTearDown(old.close);
    await old
        .into(old.divers)
        .insert(
          DiversCompanion.insert(
            id: 'd1',
            name: 'Diver',
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    await old
        .into(old.diverSettings)
        .insert(
          DiverSettingsCompanion.insert(
            id: 's1',
            diverId: 'd1',
            createdAt: 0,
            updatedAt: 11,
          ),
        );
    // A change log trigger names the column, and a database this old has none.
    await dropChangeLogTriggers(old);
    await old.customStatement(
      'ALTER TABLE diver_settings DROP COLUMN show_modeled_buoyancy',
    );
    await old.customStatement('PRAGMA user_version = $version');
    await old.close();

    final db = open();
    addTearDown(db.close);
    return db;
  }

  test('v790 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(790));
    expect(AppDatabase.migrationVersions, contains(790));
  });

  for (final version in [700, 790]) {
    test(
      'a v$version database without the column gets it, turned on',
      () async {
        final db = await reopenedFrom(version);
        final row = await db.select(db.diverSettings).getSingle();
        expect(row.showModeledBuoyancy, isTrue);
        expect(row.updatedAt, 11);
      },
    );
  }
}
