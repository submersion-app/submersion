import 'dart:io';

import 'package:drift/drift.dart' show ApplyInterceptor;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as raw;

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/open_check/open_check_store.dart';
import 'package:submersion/core/database/open_check/structure_check.dart';

import '../../../helpers/statement_counter.dart';

/// Launch runs the full open pass only when the database needs it (issue
/// #6053). Every test starts from a file one open has already been through.
void main() {
  late Directory dir;
  late File file;
  final openDatabases = <AppDatabase>[];

  Future<AppDatabase> open({
    bool headless = false,
    StatementCounter? counter,
  }) async {
    final executor = NativeDatabase(file, setup: registerAppSqlFunctions);
    final db = AppDatabase(
      counter == null ? executor : executor.interceptWith(counter),
      headless: headless,
    );
    openDatabases.add(db);
    await db.customSelect('SELECT 1').get();
    return db;
  }

  Future<void> close(AppDatabase db) async {
    openDatabases.remove(db);
    await db.close();
  }

  /// Changes the file as something other than this build would, with nothing
  /// watching. The change log triggers go first: they call functions only the
  /// app registers.
  void edit(List<String> statements) {
    final db = raw.sqlite3.open(file.path);
    try {
      final triggers = db.select(
        "SELECT name FROM sqlite_master WHERE type = 'trigger' "
        "AND name LIKE 'change_log_trg_%'",
      );
      for (final row in triggers) {
        db.execute('DROP TRIGGER "${row['name']}"');
      }
      statements.forEach(db.execute);
    } finally {
      db.close();
    }
  }

  Future<int> count(AppDatabase db, String from) async =>
      (await db.customSelect('SELECT COUNT(*) AS c FROM $from').getSingle())
          .read<int>('c');

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('launch_decision');
    file = File(p.join(dir.path, 'library.db'));
  });

  tearDown(() async {
    for (final db in openDatabases.toList()) {
      await close(db);
    }
    dir.deleteSync(recursive: true);
  });

  group('a database that has been through the pass', () {
    setUp(() async => close(await open()));

    test('skips it at the next open', () async {
      final counter = StatementCounter();
      final db = await open(counter: counter);

      expect(db.ranFullPass, isFalse);
      // The full pass runs over a thousand.
      expect(counter.statements.length, lessThan(120));
    });

    for (final (what, statements) in [
      ('an index is missing', ['DROP INDEX idx_dives_diver_datetime']),
      ('a column is missing', ['ALTER TABLE dives DROP COLUMN weather_code']),
      ('a retired table is back', ['CREATE TABLE backup_info (id TEXT)']),
      ('its stamp is gone', ['UPDATE open_check SET stamp = NULL']),
      (
        'another build stamped it',
        ["UPDATE open_check SET stamp = 'another build'"],
      ),
      ('repairs are owed', ['UPDATE open_check SET repairs_owed = 1']),
    ]) {
      test('runs it once when $what', () async {
        edit(statements);

        final db = await open();
        expect(db.ranFullPass, isTrue);
        expect(await findStructureDifferences(db), isEmpty);
        expect(await OpenCheckStore.read(db), (
          stamp: openStampFor(db),
          repairsOwed: false,
        ));
        await close(db);

        expect((await open()).ranFullPass, isFalse);
      });
    }

    for (final (what, statements) in [
      ('dives.weather_code', ['ALTER TABLE dives DROP COLUMN weather_code']),
      (
        'dive_tanks.transmitter_serial',
        ['ALTER TABLE dive_tanks DROP COLUMN transmitter_serial'],
      ),
      (
        'diver_settings.trend_gap_collapse_months',
        [
          'ALTER TABLE diver_settings DROP COLUMN '
              'trend_gap_collapse_months',
        ],
      ),
      (
        'trips.parent_trip_id',
        [
          'DROP INDEX IF EXISTS idx_trips_parent_trip_id',
          'ALTER TABLE trips DROP COLUMN parent_trip_id',
        ],
      ),
      ('buddies.name_suffix', ['ALTER TABLE buddies DROP COLUMN name_suffix']),
      ('saved_queries', ['DROP TABLE saved_queries']),
      ('site_features', ['DROP TABLE site_features']),
    ]) {
      test('gets $what back', () async {
        edit(statements);
        expect(await findStructureDifferences(await open()), isEmpty);
      });
    }

    test('gets deleted built-in list entries back without the pass', () async {
      const builtIns = [
        'dive_types',
        'dive_roles',
        'service_kinds',
        'certification_currency_rules',
        'site_types',
        'pre_dive_checklist_templates',
        'pre_dive_checklist_template_items',
      ];
      final before = await open();
      final counts = [for (final t in builtIns) await count(before, t)];
      expect(counts, everyElement(greaterThan(0)));
      await close(before);
      edit([for (final t in builtIns) 'DELETE FROM $t']);

      final db = await open();
      expect(db.ranFullPass, isFalse);
      expect([for (final t in builtIns) await count(db, t)], counts);
      expect(
        await count(db, 'service_kinds WHERE default_category IS NOT NULL'),
        greaterThan(0),
      );
    });

    for (final (what, statements) in [
      ('skips the pass', <String>[]),
      ('runs the pass', ['UPDATE open_check SET stamp = NULL']),
    ]) {
      test('has foreign keys and the change log when it $what', () async {
        edit(statements);
        final db = await open();

        final keys = await db.customSelect('PRAGMA foreign_keys').getSingle();
        expect(keys.data.values.single, 1);
        final nested = await db
            .customSelect('PRAGMA recursive_triggers')
            .getSingle();
        expect(nested.data.values.single, 1);
        expect(
          await count(
            db,
            "sqlite_master WHERE type = 'trigger' "
            "AND name LIKE 'change_log_trg_%'",
          ),
          greaterThan(0),
        );
      });
    }

    test('runs the pass when the check itself fails', () async {
      final counter = StatementCounter(failOn: 'FROM open_check');
      final db = await open(counter: counter);
      expect(db.ranFullPass, isTrue);
    });

    test('a repair that fails is owed to the next open', () async {
      edit(['UPDATE open_check SET stamp = NULL']);
      final counter = StatementCounter(failOn: 't.shared_computer_ids IS NULL');

      final db = await open(counter: counter);
      expect(await OpenCheckStore.read(db), (
        stamp: openStampFor(db),
        repairsOwed: true,
      ));
      await close(db);

      final next = await open();
      expect(next.ranFullPass, isTrue);
      expect((await OpenCheckStore.read(next)).repairsOwed, isFalse);
    });

    test('a headless open leaves the stamp and the mark to the app', () async {
      edit(["UPDATE open_check SET stamp = 'old', repairs_owed = 1"]);

      final db = await open(headless: true);
      expect(db.ranFullPass, isFalse);
      expect(await OpenCheckStore.read(db), (stamp: 'old', repairsOwed: true));
    });

    test('a headless open heals a missing column and saves no stamp', () async {
      edit([
        "UPDATE open_check SET stamp = 'old', repairs_owed = 1",
        'ALTER TABLE dives DROP COLUMN weather_code',
      ]);

      final db = await open(headless: true);
      expect(db.ranFullPass, isTrue);
      expect(await findStructureDifferences(db), isEmpty);
      expect(await OpenCheckStore.read(db), (stamp: 'old', repairsOwed: true));
    });
  });

  // A type or NOT NULL that the ladder spells another way than the tables
  // would run the full pass at every launch, for good.
  for (final version in const [90, 160, 218, 346]) {
    test('a library from schema $version settles after its upgrade', () async {
      final schema = File(
        p.join('test', 'fixtures', 'schemas', 'v$version.sql'),
      ).readAsStringSync();
      final old = raw.sqlite3.open(file.path);
      old.execute(schema);
      old.execute('PRAGMA user_version = $version');
      old.close();

      final db = await open();
      expect(await findStructureDifferences(db), isEmpty);
      await close(db);

      expect((await open()).ranFullPass, isFalse);
    });
  }
}
