import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';

/// Schema v650: dive_centers.whatsapp (issue #5660), a center's WhatsApp
/// number as typed. Nullable, no backfill; the sync floor moves to it.
void main() {
  NativeDatabase dbAt(int version, {bool withColumn = false}) =>
      NativeDatabase.memory(
        setup: (rawDb) {
          rawDb.execute('PRAGMA user_version = $version');
          rawDb.execute(
            'CREATE TABLE dive_centers (id TEXT NOT NULL PRIMARY KEY, '
            'name TEXT NOT NULL, phone TEXT, created_at INTEGER NOT NULL, '
            'updated_at INTEGER NOT NULL'
            "${withColumn ? ', whatsapp TEXT' : ''})",
          );
          rawDb.execute(
            'INSERT INTO dive_centers (id, name, phone, created_at, '
            "updated_at) VALUES ('c1', 'Reef Divers', '+62 361 555', 1, 1)",
          );
          if (withColumn) {
            rawDb.execute("UPDATE dive_centers SET whatsapp = '+62 812'");
          }
        },
      );

  Future<Map<String, Object?>> storedRow(AppDatabase db) async =>
      (await db
              .customSelect('SELECT id, phone, whatsapp FROM dive_centers')
              .getSingle())
          .data;

  Future<Map<String, Object?>> column(AppDatabase db) async {
    final columns = await db
        .customSelect("PRAGMA table_info('dive_centers')")
        .get();
    // Its place in the table differs between an upgraded and a new one.
    return {...columns.singleWhere((c) => c.data['name'] == 'whatsapp').data}
      ..remove('cid');
  }

  test('v650 is in the ladder, and the floor moved to it', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(650));
    expect(AppDatabase.migrationVersions, contains(650));
    expect(
      AppDatabase.minimumCompatibleSchemaVersion,
      greaterThanOrEqualTo(650),
    );
  });

  test('upgrading adds a null column and keeps the phone number', () async {
    final db = AppDatabase(dbAt(465));
    addTearDown(db.close);
    expect(await storedRow(db), {
      'id': 'c1',
      'phone': '+62 361 555',
      'whatsapp': null,
    });
  });

  test('a database already carrying the column keeps its number', () async {
    final db = AppDatabase(dbAt(465, withColumn: true));
    addTearDown(db.close);
    expect((await storedRow(db))['whatsapp'], '+62 812');
  });

  test('a database stamped v650 without the column gets it back', () async {
    final db = AppDatabase(dbAt(650));
    addTearDown(db.close);
    expect((await storedRow(db))['whatsapp'], isNull);
  });

  test('a fresh database matches the upgraded one', () async {
    final upgraded = AppDatabase(dbAt(465));
    addTearDown(upgraded.close);
    final fresh = AppDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    addTearDown(fresh.close);
    expect(await column(upgraded), await column(fresh));
  });
}
