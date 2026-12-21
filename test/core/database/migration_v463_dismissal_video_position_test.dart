import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';

/// Schema v463: a dismissed diver's moment in a video (issue #5887), a
/// nullable column on media_diver_dismissals. A photo dismissal leaves it
/// empty. The sync floor holds: an older peer ignores the column.
void main() {
  Future<List<String>> columns(AppDatabase db) async =>
      (await db
              .customSelect("PRAGMA table_info('media_diver_dismissals')")
              .get())
          .map((c) => c.read<String>('name'))
          .toList();

  test('v463 is in the ladder', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(463));
    expect(AppDatabase.migrationVersions, contains(463));
  });

  test('this rung did not move the sync floor', () {
    expect(AppDatabase.minimumCompatibleSchemaVersion, isNot(463));
  });

  test('a fresh database has the column', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    expect(await columns(db), contains('video_position_ms'));
  });

  /// A database at v462: a media table and the dismissals as v462 made it.
  NativeDatabase dbAt462() => NativeDatabase.memory(
    setup: (raw) {
      raw.execute('PRAGMA user_version = 462');
      raw.execute('CREATE TABLE media (id TEXT NOT NULL PRIMARY KEY)');
      raw.execute(
        'CREATE TABLE media_diver_dismissals (id TEXT NOT NULL PRIMARY KEY, '
        'media_id TEXT NOT NULL, box_x REAL NOT NULL, box_y REAL NOT NULL, '
        'box_width REAL NOT NULL, box_height REAL NOT NULL, '
        'created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, hlc TEXT)',
      );
    },
  );

  test('upgrading from v462 adds the column', () async {
    final db = AppDatabase(dbAt462());
    addTearDown(db.close);

    expect(await columns(db), contains('video_position_ms'));
  });
}
