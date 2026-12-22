import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v417: `media.dive_center_id`, the owner column that makes a media
/// row a photo of a dive center (issue #1744). Nullable, no backfill, so the
/// sync floor holds.
void main() {
  NativeDatabase dbAt(int version, {bool withColumn = false}) =>
      NativeDatabase.memory(
        setup: (rawDb) {
          rawDb.execute('PRAGMA user_version = $version');
          final extra = withColumn ? ', dive_center_id TEXT' : '';
          rawDb.execute(
            'CREATE TABLE media (id TEXT NOT NULL PRIMARY KEY, '
            'file_path TEXT$extra)',
          );
          rawDb.execute(
            withColumn
                ? "INSERT INTO media (id, file_path, dive_center_id) "
                      "VALUES ('m1', 'a.jpg', 'c1')"
                : "INSERT INTO media (id, file_path) VALUES ('m1', 'a.jpg')",
          );
        },
      );

  Future<Set<String>> columns(AppDatabase db) async =>
      (await db.customSelect("PRAGMA table_info('media')").get())
          .map((r) => r.read<String>('name'))
          .toSet();

  Future<Set<String>> indexes(AppDatabase db) async =>
      (await db.customSelect("PRAGMA index_list('media')").get())
          .map((r) => r.read<String>('name'))
          .toSet();

  test('v417 is in the ladder and keeps the floor', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(417));
    expect(AppDatabase.migrationVersions, contains(417));
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(417));
  });

  test('upgrading from v416 adds media.dive_center_id and its index', () async {
    final db = AppDatabase(dbAt(416));
    addTearDown(db.close);
    expect(await columns(db), contains('dive_center_id'));
    expect(await indexes(db), contains('idx_media_dive_center_id'));
    final row = await db
        .customSelect("SELECT dive_center_id FROM media WHERE id = 'm1'")
        .getSingle();
    expect(row.data['dive_center_id'], isNull);
  });

  test('a database already carrying the column keeps its values', () async {
    final db = AppDatabase(dbAt(416, withColumn: true));
    addTearDown(db.close);
    final row = await db
        .customSelect("SELECT dive_center_id FROM media WHERE id = 'm1'")
        .getSingle();
    expect(row.data['dive_center_id'], 'c1');
    expect(await indexes(db), contains('idx_media_dive_center_id'));
  });
}
