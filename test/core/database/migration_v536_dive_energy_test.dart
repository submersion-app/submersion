import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/change_log/change_log_policy.dart';
import 'package:submersion/core/database/database.dart';

/// Schema v536: local active-energy candidates and HealthKit export receipts.
/// Neither table syncs, so the compatibility floor remains unchanged.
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

  test('v536 is in the migration ladder and leaves the floor alone', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(536));
    expect(AppDatabase.migrationVersions, contains(536));
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(536));
  });

  test('a fresh database has both energy tables', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    expect(await tables(db), {'dive_energy_records', 'dive_energy_exports'});
    expect(changeLogTables['dive_energy_records'], ChangeLogClass.excluded);
    expect(changeLogTables['dive_energy_exports'], ChangeLogClass.excluded);
  });

  test('upgrading from v533 creates both energy tables', () async {
    final db = AppDatabase(
      NativeDatabase.memory(
        setup: (raw) {
          raw.execute('PRAGMA user_version = 533');
          raw.execute('CREATE TABLE dives (id TEXT NOT NULL PRIMARY KEY)');
        },
      ),
    );
    addTearDown(db.close);

    expect(await tables(db), {'dive_energy_records', 'dive_energy_exports'});
  });

  test('beforeOpen repairs both tables on a current database', () async {
    final db = AppDatabase(
      NativeDatabase.memory(
        setup: (raw) {
          raw.execute('PRAGMA user_version = 536');
          raw.execute('CREATE TABLE dives (id TEXT NOT NULL PRIMARY KEY)');
        },
      ),
    );
    addTearDown(db.close);

    expect(await tables(db), {'dive_energy_records', 'dive_energy_exports'});
  });
}
