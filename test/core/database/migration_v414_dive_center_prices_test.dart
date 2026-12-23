import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';

/// v414 adds dive centre prices, trip cost lines, a dive's own cost, a
/// centre's prices-as-of date and centre tags (issue #5286). New tables and
/// nullable or defaulted columns; the compatibility floor does not move.
void main() {
  AppDatabase open([File? file]) => AppDatabase(
    file == null
        ? NativeDatabase.memory(setup: registerAppSqlFunctions)
        : NativeDatabase(file, setup: registerAppSqlFunctions),
  );

  Future<Set<String>> columns(AppDatabase db, String table) async => {
    for (final c in await db.customSelect("PRAGMA table_info('$table')").get())
      c.read<String>('name'),
  };

  Future<Map<String, String>> foreignKeys(AppDatabase db, String table) async =>
      {
        for (final k
            in await db.customSelect("PRAGMA foreign_key_list('$table')").get())
          '${k.read<String>('table')}.${k.read<String>('from')}': k
              .read<String>('on_delete'),
      };

  test('v414 is in the migration ladder and keeps the floor', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(414));
    expect(AppDatabase.migrationVersions, contains(414));
    // v414 itself does not move the floor; later rungs (v433) may raise it.
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(414));
  });

  test('a fresh database has the price table, its columns and keys', () async {
    final db = open();
    addTearDown(db.close);
    expect(await columns(db, 'dive_center_prices'), {
      'id',
      'dive_center_id',
      'kind',
      'label',
      'dive_count',
      'unit',
      'amount',
      'currency',
      'notes',
      'sort_order',
      'created_at',
      'updated_at',
      'hlc',
    });
    expect(await foreignKeys(db, 'dive_center_prices'), {
      'dive_centers.dive_center_id': 'CASCADE',
    });
  });

  test(
    'a fresh database has the trip cost table, its columns and keys',
    () async {
      final db = open();
      addTearDown(db.close);
      expect(await columns(db, 'trip_costs'), {
        'id',
        'trip_id',
        'diver_id',
        'dive_center_id',
        'source_price_id',
        'kind',
        'description',
        'quantity',
        'unit_amount',
        'currency',
        'status',
        'paid_on',
        'notes',
        'sort_order',
        'created_at',
        'updated_at',
        'hlc',
        // v467 (issue #5959).
        'dives_each',
        'course_id',
      });
      expect(await foreignKeys(db, 'trip_costs'), {
        'trips.trip_id': 'NO ACTION',
        'divers.diver_id': 'CASCADE',
        'dive_centers.dive_center_id': 'SET NULL',
        'courses.course_id': 'SET NULL',
      });
    },
  );

  test('dives, dive centres and tags gain their columns', () async {
    final db = open();
    addTearDown(db.close);
    expect(await columns(db, 'dives'), containsAll(['cost', 'cost_currency']));
    expect(await columns(db, 'dive_centers'), contains('prices_as_of'));
    expect(await columns(db, 'tags'), contains('applies_to_centers'));
  });

  test('centre tags are unique per centre and tag', () async {
    final db = open();
    addTearDown(db.close);
    expect(await columns(db, 'dive_center_tags'), {
      'id',
      'dive_center_id',
      'tag_id',
      'created_at',
      'hlc',
    });
    await db.customStatement(
      "INSERT INTO dive_centers (id, name, created_at, updated_at) "
      "VALUES ('c', 'Centre', 0, 0)",
    );
    await db.customStatement(
      "INSERT INTO tags (id, name, created_at, updated_at) "
      "VALUES ('t', 'Avoid', 0, 0)",
    );
    Future<void> link(String id) => db.customStatement(
      'INSERT INTO dive_center_tags (id, dive_center_id, tag_id, created_at) '
      "VALUES ('$id', 'c', 't', 0)",
    );
    await link('a');
    await expectLater(link('b'), throwsA(anything));
  });

  test('a tag that existed before is not a centre tag', () async {
    final db = open();
    addTearDown(db.close);
    await db.customStatement(
      "INSERT INTO tags (id, name, created_at, updated_at) "
      "VALUES ('t', 'Old', 0, 0)",
    );
    final row = await db
        .customSelect("SELECT applies_to_centers FROM tags WHERE id = 't'")
        .getSingle();
    expect(row.read<int>('applies_to_centers'), 0);
  });

  test('reopening a database heals a lost price table', () async {
    final dir = await Directory.systemTemp.createTemp('v414');
    addTearDown(() => dir.delete(recursive: true));
    final file = File(p.join(dir.path, 'db.sqlite'));
    final first = open(file);
    await first.customStatement('DROP TABLE dive_center_prices');
    await first.close();
    final second = open(file);
    addTearDown(second.close);
    expect(await columns(second, 'dive_center_prices'), contains('amount'));
  });
}
