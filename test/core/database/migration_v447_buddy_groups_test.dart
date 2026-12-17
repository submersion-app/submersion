import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';

/// v447 adds buddy groups, their members, buddy tags and the Buddies list's
/// saved grouping (issue #5814). New tables and nullable or defaulted
/// columns; the compatibility floor does not move.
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

  Future<void> seedBuddyAndGroup(AppDatabase db) async {
    await db.customStatement(
      "INSERT INTO divers (id, name, created_at, updated_at) "
      "VALUES ('d1', 'Diver', 0, 0)",
    );
    await db.customStatement(
      "INSERT INTO buddies (id, diver_id, name, created_at, updated_at) "
      "VALUES ('b1', 'd1', 'Maria', 0, 0)",
    );
    await db.customStatement(
      "INSERT INTO buddy_groups (id, diver_id, name, created_at, updated_at) "
      "VALUES ('g1', 'd1', 'Ocean Divers staff', 0, 0)",
    );
  }

  test('v447 is in the migration ladder and keeps the floor', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(447));
    expect(AppDatabase.migrationVersions, contains(447));
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(447));
  });

  test('a fresh database has the group table, its columns and keys', () async {
    final db = open();
    addTearDown(db.close);
    expect(await columns(db, 'buddy_groups'), {
      'id',
      'diver_id',
      'name',
      'dive_center_id',
      'notes',
      'created_at',
      'updated_at',
      'hlc',
    });
    expect(await foreignKeys(db, 'buddy_groups'), {
      'divers.diver_id': 'NO ACTION',
      'dive_centers.dive_center_id': 'SET NULL',
    });
  });

  test('a fresh database has the member and buddy tag junctions', () async {
    final db = open();
    addTearDown(db.close);
    expect(await columns(db, 'buddy_group_members'), {
      'id',
      'group_id',
      'buddy_id',
      'created_at',
      'hlc',
    });
    expect(await foreignKeys(db, 'buddy_group_members'), {
      'buddy_groups.group_id': 'CASCADE',
      'buddies.buddy_id': 'CASCADE',
    });
    expect(await columns(db, 'buddy_tags'), {
      'id',
      'buddy_id',
      'tag_id',
      'created_at',
      'hlc',
    });
    expect(await foreignKeys(db, 'buddy_tags'), {
      'buddies.buddy_id': 'CASCADE',
      'tags.tag_id': 'CASCADE',
    });
  });

  test('tags and diver settings gain their columns', () async {
    final db = open();
    addTearDown(db.close);
    expect(await columns(db, 'tags'), contains('applies_to_buddies'));
    expect(
      await columns(db, 'diver_settings'),
      contains('buddy_list_group_by'),
    );
  });

  test('a tag that existed before is not a buddy tag', () async {
    final db = open();
    addTearDown(db.close);
    await db.customStatement(
      "INSERT INTO tags (id, name, created_at, updated_at) "
      "VALUES ('t', 'Instructor', 0, 0)",
    );
    final row = await db
        .customSelect("SELECT applies_to_buddies FROM tags WHERE id = 't'")
        .getSingle();
    expect(row.read<int>('applies_to_buddies'), 0);
  });

  test('a buddy is in a group at most once', () async {
    final db = open();
    addTearDown(db.close);
    await seedBuddyAndGroup(db);
    await db.customStatement(
      'INSERT INTO buddy_group_members (id, group_id, buddy_id, created_at) '
      "VALUES ('m1', 'g1', 'b1', 0)",
    );
    expect(
      () => db.customStatement(
        'INSERT INTO buddy_group_members (id, group_id, buddy_id, created_at) '
        "VALUES ('m2', 'g1', 'b1', 0)",
      ),
      throwsA(anything),
    );
  });

  test('a buddy carries a tag at most once', () async {
    final db = open();
    addTearDown(db.close);
    await seedBuddyAndGroup(db);
    await db.customStatement(
      "INSERT INTO tags (id, name, created_at, updated_at) "
      "VALUES ('t', 'Instructor', 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO buddy_tags (id, buddy_id, tag_id, created_at) '
      "VALUES ('l1', 'b1', 't', 0)",
    );
    expect(
      () => db.customStatement(
        'INSERT INTO buddy_tags (id, buddy_id, tag_id, created_at) '
        "VALUES ('l2', 'b1', 't', 0)",
      ),
      throwsA(anything),
    );
  });

  test('deleting a buddy deletes its memberships and tag links', () async {
    final db = open();
    addTearDown(db.close);
    await seedBuddyAndGroup(db);
    await db.customStatement(
      "INSERT INTO tags (id, name, created_at, updated_at) "
      "VALUES ('t', 'Instructor', 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO buddy_group_members (id, group_id, buddy_id, created_at) '
      "VALUES ('m1', 'g1', 'b1', 0)",
    );
    await db.customStatement(
      'INSERT INTO buddy_tags (id, buddy_id, tag_id, created_at) '
      "VALUES ('l1', 'b1', 't', 0)",
    );
    await db.customStatement("DELETE FROM buddies WHERE id = 'b1'");
    final members = await db
        .customSelect('SELECT id FROM buddy_group_members')
        .get();
    final links = await db.customSelect('SELECT id FROM buddy_tags').get();
    expect(members, isEmpty);
    expect(links, isEmpty);
  });

  test('reopening a database heals lost group tables', () async {
    final dir = await Directory.systemTemp.createTemp('v447');
    addTearDown(() => dir.delete(recursive: true));
    final file = File(p.join(dir.path, 'db.sqlite'));
    final first = open(file);
    await first.customStatement('DROP TABLE buddy_group_members');
    await first.customStatement('DROP TABLE buddy_tags');
    await first.customStatement('DROP TABLE buddy_groups');
    await first.close();
    final second = open(file);
    addTearDown(second.close);
    expect(await columns(second, 'buddy_groups'), contains('dive_center_id'));
    expect(await columns(second, 'buddy_group_members'), contains('buddy_id'));
    expect(await columns(second, 'buddy_tags'), contains('tag_id'));
  });

  test("a buddy's memberships are found by index, fresh or healed", () async {
    final dir = await Directory.systemTemp.createTemp('v447-index');
    addTearDown(() => dir.delete(recursive: true));
    final file = File(p.join(dir.path, 'db.sqlite'));
    Future<String> plan(AppDatabase db) async => [
      for (final r
          in await db
              .customSelect(
                'EXPLAIN QUERY PLAN SELECT group_id FROM buddy_group_members '
                "WHERE buddy_id = 'b1'",
              )
              .get())
        r.read<String>('detail'),
    ].join(' ');
    final first = open(file);
    // A SEARCH on buddy_id, not a SCAN through the (group, buddy) index.
    expect(await plan(first), contains('SEARCH buddy_group_members'));
    await first.customStatement('DROP TABLE buddy_group_members');
    await first.close();
    final second = open(file);
    addTearDown(second.close);
    expect(await plan(second), contains('SEARCH buddy_group_members'));
  });
}
