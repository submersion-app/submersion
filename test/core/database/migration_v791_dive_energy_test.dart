import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/change_log/change_log_policy.dart';
import 'package:submersion/core/database/database.dart';

/// Schema v791: local active-energy candidates and HealthKit export receipts.
/// Neither table syncs, so the compatibility floor remains at v780.
void main() {
  Future<Set<String>> tables(AppDatabase db) async => {
    for (final row
        in await db
            .customSelect(
              "SELECT name FROM sqlite_master WHERE type = 'table' "
              "AND name IN ('dive_energy_records', 'dive_energy_exports')",
            )
            .get())
      row.read<String>('name'),
  };

  test('v791 is in the migration ladder and leaves the v780 floor alone', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(791));
    expect(AppDatabase.migrationVersions, contains(791));
    expect(AppDatabase.minimumCompatibleSchemaVersion, 780);
  });

  test('a fresh database has both energy tables', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    expect(await tables(db), {'dive_energy_records', 'dive_energy_exports'});
    // A deleted dive's calories come back with it, as its other readings do.
    expect(
      changeLogTables['dive_energy_records'],
      ChangeLogClass.deleteCopyOnly,
    );
    expect(changeLogTables['dive_energy_exports'], ChangeLogClass.excluded);
  });

  for (final from in [690, 780, 790]) {
    test('upgrading from v$from creates both energy tables', () async {
      final db = AppDatabase(
        NativeDatabase.memory(
          setup: (raw) {
            raw.execute('PRAGMA user_version = $from');
            raw.execute('CREATE TABLE dives (id TEXT NOT NULL PRIMARY KEY)');
            raw.execute(
              'CREATE TABLE species (id TEXT NOT NULL PRIMARY KEY, '
              'common_name TEXT NOT NULL, scientific_name TEXT, '
              'category TEXT NOT NULL, taxonomy_class TEXT, description TEXT, '
              'photo_path TEXT, is_built_in INTEGER NOT NULL DEFAULT 0, '
              'hlc TEXT, is_group INTEGER NOT NULL DEFAULT 0)',
            );
          },
        ),
      );
      addTearDown(db.close);

      expect(await tables(db), {'dive_energy_records', 'dive_energy_exports'});
    });
  }

  test('beforeOpen repairs both tables on a current database', () async {
    final db = AppDatabase(
      NativeDatabase.memory(
        setup: (raw) {
          raw.execute('PRAGMA user_version = 791');
          raw.execute('CREATE TABLE dives (id TEXT NOT NULL PRIMARY KEY)');
          raw.execute(
            'CREATE TABLE species (id TEXT NOT NULL PRIMARY KEY, '
            'common_name TEXT NOT NULL, scientific_name TEXT, '
            'category TEXT NOT NULL, taxonomy_class TEXT, description TEXT, '
            'photo_path TEXT, is_built_in INTEGER NOT NULL DEFAULT 0, '
            'hlc TEXT, is_group INTEGER NOT NULL DEFAULT 0)',
          );
        },
      ),
    );
    addTearDown(db.close);

    expect(await tables(db), {'dive_energy_records', 'dive_energy_exports'});
  });
}
