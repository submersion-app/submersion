import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';

/// Schema v780: what a gear item sold for and to whom (issue #6254).
void main() {
  const columns = [
    'buyer_buddy_id',
    'buyer_dive_center_id',
    'sale_price',
    'sale_currency',
  ];

  /// An older database: `equipment` without the four columns, and one item.
  /// With [parents], the tables the buyer links point at.
  NativeDatabase setupDb({
    int userVersion = 700,
    bool parents = true,
    bool withColumns = false,
  }) => NativeDatabase.memory(
    setup: (rawDb) {
      rawDb.execute('PRAGMA user_version = $userVersion');
      if (parents) {
        rawDb
          ..execute('CREATE TABLE buddies (id TEXT NOT NULL PRIMARY KEY)')
          ..execute('CREATE TABLE dive_centers (id TEXT NOT NULL PRIMARY KEY)');
      }
      final extra = withColumns
          ? ', buyer_buddy_id TEXT, buyer_dive_center_id TEXT, '
                'sale_price REAL, sale_currency TEXT'
          : '';
      rawDb.execute(
        'CREATE TABLE equipment (id TEXT NOT NULL PRIMARY KEY, '
        'name TEXT NOT NULL$extra)',
      );
      rawDb.execute("INSERT INTO equipment (id, name) VALUES ('e1', 'Reg')");
      if (withColumns) {
        rawDb.execute(
          "UPDATE equipment SET sale_price = 250, sale_currency = 'EUR'",
        );
      }
    },
  );

  Future<Map<String, Object?>> stored(AppDatabase db) async =>
      (await db
              .customSelect('SELECT ${columns.join(', ')} FROM equipment')
              .getSingle())
          .data;

  Future<Map<String, Object?>> shape(AppDatabase db) async => {
    for (final c
        in await db.customSelect("PRAGMA table_info('equipment')").get())
      if (columns.contains(c.data['name']))
        '${c.data['name']}': (c.data['type'], c.data['notnull']),
  };

  test('v780 is in the ladder and raised the floor', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(780));
    expect(AppDatabase.migrationVersions, contains(780));
    expect(
      AppDatabase.migrationStepCount(779),
      AppDatabase.migrationStepCount(780) + 1,
    );
    expect(
      AppDatabase.minimumCompatibleSchemaVersion,
      greaterThanOrEqualTo(780),
    );
  });

  test('an existing item has no sale', () async {
    final db = AppDatabase(setupDb());
    addTearDown(db.close);
    expect(await stored(db), {for (final c in columns) c: null});
  });

  test('columns already there keep their values', () async {
    final db = AppDatabase(setupDb(withColumns: true));
    addTearDown(db.close);
    final row = await stored(db);
    expect(row['sale_price'], 250);
    expect(row['sale_currency'], 'EUR');
  });

  test('a database stamped v780 without the columns heals on open', () async {
    final db = AppDatabase(setupDb(userVersion: 780));
    addTearDown(db.close);
    expect((await shape(db)).keys, unorderedEquals(columns));
  });

  test('an item stays writable with no buddy or centre table', () async {
    final db = AppDatabase(setupDb(parents: false));
    addTearDown(db.close);
    await db.customStatement("UPDATE equipment SET name = 'Reg 2'");
    expect((await shape(db)).keys, unorderedEquals(columns));
  });

  test('a fresh database matches the upgraded one', () async {
    final upgraded = AppDatabase(setupDb());
    addTearDown(upgraded.close);
    final fresh = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    addTearDown(fresh.close);

    expect(await shape(upgraded), await shape(fresh));
    // Both keep the item when its buyer is deleted.
    for (final db in [upgraded, fresh]) {
      final keys = await db
          .customSelect("PRAGMA foreign_key_list('equipment')")
          .get();
      for (final (from, table) in [
        ('buyer_buddy_id', 'buddies'),
        ('buyer_dive_center_id', 'dive_centers'),
      ]) {
        final key = keys.singleWhere((k) => k.data['from'] == from);
        expect(key.data['table'], table);
        expect(key.data['on_delete'], 'SET NULL');
      }
    }
  });
}
