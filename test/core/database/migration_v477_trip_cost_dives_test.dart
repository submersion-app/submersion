import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v477 (issue #5959): how many dives one of a trip cost line covers,
/// the course a line pays for, and trip_cost_dives, the dives that used a
/// line. A new synced table and two nullable columns, so the floor holds.
void main() {
  Future<List<String>> columns(AppDatabase db, String table) async =>
      (await db.customSelect("PRAGMA table_info('$table')").get())
          .map((c) => c.read<String>('name'))
          .toList();

  test('v477 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(477));
    expect(AppDatabase.migrationVersions, contains(477));
  });

  test('this rung did not move the sync floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(477));
  });

  test('a fresh database has the table and the columns', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    expect(await columns(db, 'trip_cost_dives'), [
      'id',
      'trip_cost_id',
      'dive_id',
      'created_at',
      'hlc',
    ]);
    expect(
      await columns(db, 'trip_costs'),
      containsAll(['dives_each', 'course_id']),
    );
  });

  /// A database stamped [version] with trip_costs as v414 made it, holding
  /// one line.
  NativeDatabase dbAt(int version) => NativeDatabase.memory(
    setup: (raw) {
      raw.execute('PRAGMA user_version = $version');
      raw.execute('CREATE TABLE trips (id TEXT NOT NULL PRIMARY KEY)');
      raw.execute('CREATE TABLE divers (id TEXT NOT NULL PRIMARY KEY)');
      raw.execute('CREATE TABLE dives (id TEXT NOT NULL PRIMARY KEY)');
      raw.execute('CREATE TABLE courses (id TEXT NOT NULL PRIMARY KEY)');
      raw.execute(
        'CREATE TABLE trip_costs (id TEXT NOT NULL PRIMARY KEY, '
        'trip_id TEXT NOT NULL, diver_id TEXT NOT NULL, '
        'dive_center_id TEXT, source_price_id TEXT, kind TEXT NOT NULL, '
        "description TEXT NOT NULL DEFAULT '', "
        'quantity REAL NOT NULL DEFAULT 1.0, unit_amount REAL NOT NULL, '
        'currency TEXT, status TEXT NOT NULL, paid_on INTEGER, '
        "notes TEXT NOT NULL DEFAULT '', "
        'sort_order INTEGER NOT NULL DEFAULT 0, '
        'created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, hlc TEXT)',
      );
      raw.execute(
        'INSERT INTO trip_costs (id, trip_id, diver_id, kind, quantity, '
        'unit_amount, status, created_at, updated_at) '
        "VALUES ('c1', 't1', 'd1', 'divePackage', 4, 121.8, 'paid', 1, 1)",
      );
    },
  );

  // v468 reached main first, so a database can hold it without this rung.
  for (final version in [462, 468]) {
    test(
      'upgrading from v$version keeps the lines, fills nothing in',
      () async {
        final db = AppDatabase(dbAt(version));
        addTearDown(db.close);

        final row = await db
            .customSelect('SELECT * FROM trip_costs')
            .getSingle();
        expect(row.data['unit_amount'], 121.8);
        expect(row.data['quantity'], 4);
        expect(row.data, containsPair('dives_each', null));
        expect(row.data, containsPair('course_id', null));
        expect(await columns(db, 'trip_cost_dives'), contains('dive_id'));
      },
    );
  }

  test('beforeOpen adds them to a current database missing them', () async {
    final db = AppDatabase(dbAt(AppDatabase.currentSchemaVersion));
    addTearDown(db.close);

    expect(await columns(db, 'trip_cost_dives'), contains('trip_cost_id'));
    expect(await columns(db, 'trip_costs'), contains('dives_each'));
  });
}
