import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:sqlite3/sqlite3.dart' show Database;

/// Schema v440 (issue #5287): a trip can have no dates. `trips.start_date`
/// and `trips.end_date` lose NOT NULL (a table rebuild), and checklist items
/// keep their template offset in `due_offset_days` so an item applied to an
/// undated trip gets its due date once the trip is dated.
void main() {
  void createBaseSchema(Database raw) {
    raw.execute('PRAGMA user_version = 437');
    raw.execute('''
      CREATE TABLE "trips" (
        "id" TEXT NOT NULL,
        "name" TEXT NOT NULL,
        "start_date" INTEGER NOT NULL,
        "end_date" INTEGER NOT NULL,
        "notes" TEXT NOT NULL DEFAULT '',
        "created_at" INTEGER NOT NULL,
        "updated_at" INTEGER NOT NULL,
        "hlc" TEXT,
        PRIMARY KEY ("id")
      )
    ''');
    raw.execute('CREATE INDEX idx_trips_start_date ON trips(start_date)');
    raw.execute('''
      CREATE TRIGGER trips_touch AFTER UPDATE ON trips
      BEGIN SELECT 1; END
    ''');
    // A trigger on another table that names trips, as the v433 owner fold
    // triggers on media and documents do: the rebuild's rename must not
    // trip over it while trips is briefly gone.
    raw.execute('CREATE TABLE media (id TEXT PRIMARY KEY, trip_id TEXT)');
    raw.execute('''
      CREATE TRIGGER media_owner_fold_i AFTER INSERT ON media
      WHEN NEW.trip_id IN (SELECT id FROM trips)
      BEGIN SELECT 1; END
    ''');
    raw.execute('''
      CREATE TABLE trip_checklists (
        id TEXT NOT NULL PRIMARY KEY,
        trip_id TEXT NOT NULL REFERENCES trips (id)
      )
    ''');
    raw.execute('''
      CREATE TABLE trip_checklist_items (
        id TEXT NOT NULL PRIMARY KEY,
        checklist_id TEXT NOT NULL REFERENCES trip_checklists (id),
        title TEXT NOT NULL,
        due_date INTEGER,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');
    raw.execute(
      "INSERT INTO trips (id, name, start_date, end_date, notes, created_at, "
      "updated_at, hlc) VALUES ('t1', 'Red Sea', 100, 200, 'n', 1, 2, 'h1')",
    );
    raw.execute("INSERT INTO trip_checklists VALUES ('c1', 't1')");
    raw.execute(
      'INSERT INTO trip_checklist_items '
      "(id, checklist_id, title, due_date, created_at, updated_at) "
      "VALUES ('i1', 'c1', 'Passport', 50, 0, 0)",
    );
  }

  AppDatabase open() =>
      AppDatabase(NativeDatabase.memory(setup: createBaseSchema));

  Future<Map<String, int>> notNullOf(AppDatabase db, String table) async {
    final cols = await db.customSelect("PRAGMA table_info('$table')").get();
    return {
      for (final c in cols) c.read<String>('name'): c.read<int>('notnull'),
    };
  }

  test('v440 is in the ladder and raises the sync floor to 440', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(440));
    expect(AppDatabase.migrationVersions, contains(440));
    expect(
      AppDatabase.minimumCompatibleSchemaVersion,
      greaterThanOrEqualTo(440),
    );
  });

  test('trip dates become nullable and rows survive unchanged', () async {
    final db = open();
    addTearDown(db.close);

    final cols = await notNullOf(db, 'trips');
    expect(cols['start_date'], 0);
    expect(cols['end_date'], 0);
    expect(cols['name'], 1);

    final row = await db
        .customSelect("SELECT * FROM trips WHERE id = 't1'")
        .getSingle();
    expect(row.data['name'], 'Red Sea');
    expect(row.data['start_date'], 100);
    expect(row.data['end_date'], 200);
    expect(row.data['notes'], 'n');
    expect(row.data['hlc'], 'h1');

    await db.customStatement(
      "INSERT INTO trips (id, name, start_date, end_date, created_at, "
      "updated_at) VALUES ('t2', 'Someday', NULL, NULL, 0, 0)",
    );
    final undated = await db
        .customSelect("SELECT start_date FROM trips WHERE id = 't2'")
        .getSingle();
    expect(undated.data['start_date'], isNull);
  });

  test('a trigger on another table that names trips survives', () async {
    final db = open();
    addTearDown(db.close);

    final trigger = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE name = 'media_owner_fold_i'",
        )
        .get();
    // Opening ran the rung: before the legacy rename, it threw "error in
    // trigger media_owner_fold_i: no such table: main.trips".
    expect(trigger, hasLength(1));
    final cols = await notNullOf(db, 'trips');
    expect(cols['start_date'], 0);
  });

  test('the rebuild keeps indexes, triggers and child rows', () async {
    final db = open();
    addTearDown(db.close);

    final dependents = await db
        .customSelect(
          "SELECT name FROM sqlite_master WHERE tbl_name = 'trips' "
          "AND type IN ('index', 'trigger')",
        )
        .get();
    expect(
      dependents.map((r) => r.read<String>('name')),
      containsAll(['idx_trips_start_date', 'trips_touch']),
    );
    final child = await db
        .customSelect("SELECT trip_id FROM trip_checklists WHERE id = 'c1'")
        .getSingle();
    expect(child.data['trip_id'], 't1');
  });

  test('checklist items gain due_offset_days, existing rows null', () async {
    final db = open();
    addTearDown(db.close);

    final cols = await notNullOf(db, 'trip_checklist_items');
    expect(cols.containsKey('due_offset_days'), isTrue);
    expect(cols['due_offset_days'], 0);
    final item = await db
        .customSelect(
          "SELECT due_date, due_offset_days FROM trip_checklist_items "
          "WHERE id = 'i1'",
        )
        .getSingle();
    expect(item.data['due_date'], 50);
    expect(item.data['due_offset_days'], isNull);
  });

  test('running the v440 helpers again changes nothing', () async {
    final db = open();
    addTearDown(db.close);
    await db.assertUndatedTripsSchemaForTest();
    await db.assertUndatedTripsSchemaForTest();
    final cols = await notNullOf(db, 'trips');
    expect(cols['start_date'], 0);
    final count = await db
        .customSelect('SELECT COUNT(*) AS n FROM trips')
        .getSingle();
    expect(count.read<int>('n'), 1);
  });
}
