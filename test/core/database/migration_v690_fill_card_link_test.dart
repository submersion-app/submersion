import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';

/// Schema v690: dive_tanks.fill_card_id and fill_card_fills (issue #6093).
void main() {
  /// A v620 database: `dive_tanks` without the two columns, and one tank.
  NativeDatabase setupDb({int userVersion = 620}) {
    return NativeDatabase.memory(
      setup: (rawDb) {
        rawDb.execute('PRAGMA user_version = $userVersion');
        rawDb.execute('''
          CREATE TABLE dive_tanks (
            id TEXT NOT NULL PRIMARY KEY,
            dive_id TEXT NOT NULL,
            regulator_equipment_id TEXT
          )
        ''');
        rawDb.execute(
          "INSERT INTO dive_tanks (id, dive_id, regulator_equipment_id) "
          "VALUES ('t1', 'd1', 'reg-1')",
        );
      },
    );
  }

  Future<Map<String, Map<String, Object?>>> linkColumns(AppDatabase db) async {
    final cols = await db.customSelect("PRAGMA table_info('dive_tanks')").get();
    return {
      for (final c in cols)
        if ('${c.data['name']}'.startsWith('fill_card'))
          c.read<String>('name'): {
            'type': c.data['type'],
            'notnull': c.data['notnull'],
            'dflt_value': c.data['dflt_value'],
          },
    };
  }

  Future<String?> indexSql(AppDatabase db) async =>
      (await db
              .customSelect(
                "SELECT sql FROM sqlite_master WHERE type = 'index' "
                "AND name = 'idx_dive_tanks_fill_card'",
              )
              .getSingleOrNull())
          ?.read<String>('sql');

  test('v690 is in the ladder and raised the floor', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(690));
    expect(AppDatabase.migrationVersions, contains(690));
    expect(
      AppDatabase.migrationStepCount(689),
      AppDatabase.migrationStepCount(690) + 1,
    );
    expect(
      AppDatabase.minimumCompatibleSchemaVersion,
      greaterThanOrEqualTo(690),
    );
  });

  test('an existing tank keeps its data and has no card', () async {
    final db = AppDatabase(setupDb());
    addTearDown(db.close);

    final row = await db
        .customSelect(
          'SELECT regulator_equipment_id, fill_card_id, fill_card_fills '
          "FROM dive_tanks WHERE id = 't1'",
        )
        .getSingle();
    expect(row.data, {
      'regulator_equipment_id': 'reg-1',
      'fill_card_id': null,
      'fill_card_fills': null,
    });
    expect(await indexSql(db), contains('dive_tanks(fill_card_id)'));
  });

  test('a database stamped v690 without the columns heals on open', () async {
    final db = AppDatabase(setupDb(userVersion: 690));
    addTearDown(db.close);

    expect((await linkColumns(db)).keys, {'fill_card_id', 'fill_card_fills'});
    expect(await indexSql(db), isNotNull);
  });

  test('a fresh database matches the upgraded one', () async {
    final upgraded = AppDatabase(setupDb());
    addTearDown(upgraded.close);
    final fresh = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    addTearDown(fresh.close);

    final columns = await linkColumns(upgraded);
    expect(columns, hasLength(2));
    expect(columns, await linkColumns(fresh));
    expect(await indexSql(fresh), await indexSql(upgraded));

    // Both let go of a deleted card rather than block its delete.
    for (final db in [upgraded, fresh]) {
      final keys = await db
          .customSelect("PRAGMA foreign_key_list('dive_tanks')")
          .get();
      final card = keys.singleWhere((k) => k.data['from'] == 'fill_card_id');
      expect(card.data['table'], 'equipment');
      expect(card.data['on_delete'], 'SET NULL');
    }
  });
}
