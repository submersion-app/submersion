import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';

/// Schema v550: dive_centers.affiliation_numbers (issue #5661).
void main() {
  /// A v465 database: `dive_centers` with its pre-v550 columns and one
  /// center, Toucan Diving, an SSI one.
  NativeDatabase setupDb({int userVersion = 465}) {
    return NativeDatabase.memory(
      setup: (rawDb) {
        rawDb.execute('PRAGMA user_version = $userVersion');
        rawDb.execute('CREATE TABLE divers (id TEXT PRIMARY KEY)');
        rawDb.execute('''
          CREATE TABLE dive_centers (
            id TEXT NOT NULL PRIMARY KEY,
            diver_id TEXT,
            name TEXT NOT NULL,
            street TEXT,
            city TEXT,
            state_province TEXT,
            postal_code TEXT,
            latitude REAL,
            longitude REAL,
            country TEXT,
            phone TEXT,
            email TEXT,
            website TEXT,
            affiliations TEXT,
            rating REAL,
            notes TEXT NOT NULL DEFAULT '',
            fill_opens_at INTEGER,
            fill_closes_at INTEGER,
            is_permanently_closed INTEGER NOT NULL DEFAULT 0,
            logo BLOB,
            prices_as_of INTEGER,
            created_at INTEGER NOT NULL,
            updated_at INTEGER NOT NULL,
            hlc TEXT
          )
        ''');
        rawDb.execute(
          "INSERT INTO dive_centers (id, name, affiliations, created_at, "
          "updated_at) VALUES ('c1', 'Toucan Diving', 'SSI', 0, 0)",
        );
      },
    );
  }

  Future<Map<String, Object?>?> numbersColumn(AppDatabase db) async {
    final cols = await db
        .customSelect("PRAGMA table_info('dive_centers')")
        .get();
    for (final c in cols) {
      if (c.data['name'] == 'affiliation_numbers') {
        return {
          'type': c.data['type'],
          'notnull': c.data['notnull'],
          'dflt_value': c.data['dflt_value'],
        };
      }
    }
    return null;
  }

  test('v550 is in the ladder and raised the floor', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(550));
    expect(AppDatabase.migrationVersions, contains(550));
    expect(
      AppDatabase.migrationStepCount(549),
      AppDatabase.migrationStepCount(550) + 1,
    );
    expect(
      AppDatabase.minimumCompatibleSchemaVersion,
      greaterThanOrEqualTo(550),
    );
  });

  test(
    'an existing center keeps its affiliations and has no numbers',
    () async {
      final db = AppDatabase(setupDb());
      addTearDown(db.close);

      final row = await db
          .customSelect(
            'SELECT affiliations, affiliation_numbers FROM dive_centers '
            "WHERE id = 'c1'",
          )
          .getSingle();
      expect(row.read<String>('affiliations'), 'SSI');
      expect(row.read<String?>('affiliation_numbers'), isNull);
    },
  );

  test(
    'a database stamped v550 without the column gets it back in beforeOpen',
    () async {
      final db = AppDatabase(setupDb(userVersion: 550));
      addTearDown(db.close);

      expect(await numbersColumn(db), isNotNull);
    },
  );

  test('a fresh database matches the upgraded one', () async {
    final upgraded = AppDatabase(setupDb());
    addTearDown(upgraded.close);
    final fresh = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    addTearDown(fresh.close);

    final upgradedColumn = await numbersColumn(upgraded);
    expect(upgradedColumn, isNotNull);
    expect(upgradedColumn, await numbersColumn(fresh));
  });
}
