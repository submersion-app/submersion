import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/local_cache_database.dart';

/// v31: each video's check for divers and the diver tracks it found (issue
/// #5887). Never synced or backed up; losing a row costs one diver scan.

LocalCacheDatabase _existing(int version) => LocalCacheDatabase(
  NativeDatabase.memory(
    setup: (raw) => raw.execute('PRAGMA user_version = $version'),
  ),
);

Future<List<String>> _columns(LocalCacheDatabase db, String table) async =>
    (await db.customSelect("PRAGMA table_info('$table')").get())
        .map((c) => c.read<String>('name'))
        .toList();

void main() {
  test('the local cache is at least version 31', () {
    final db = LocalCacheDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    expect(db.schemaVersion, greaterThanOrEqualTo(31));
  });

  test('a fresh database has both tables', () async {
    final db = LocalCacheDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    expect(await _columns(db, 'diver_video_checks'), [
      'media_id',
      'people_detector_id',
      'tracker_version',
      'duration_ms',
      'scanned_ranges',
      'checked_at',
    ]);
    expect(await _columns(db, 'diver_tracks'), [
      'id',
      'media_id',
      'start_ms',
      'end_ms',
      'score',
      'track_path',
      'ended_in_doubt',
    ]);
  });

  test('a version 30 database gains both tables', () async {
    final db = _existing(30);
    addTearDown(db.close);

    expect(await db.select(db.diverVideoChecks).get(), isEmpty);
    expect(await db.select(db.diverTracks).get(), isEmpty);
  });

  test('a version 31 database made before tracks kept their doubt gains '
      'the column', () async {
    // A dev build of the diver tracks stamped v31 with the table as it was
    // first written, without ended_in_doubt.
    final db = LocalCacheDatabase(
      NativeDatabase.memory(
        setup: (raw) {
          raw.execute('''
            CREATE TABLE diver_tracks (
              id TEXT NOT NULL,
              media_id TEXT NOT NULL,
              start_ms INTEGER NOT NULL,
              end_ms INTEGER NOT NULL,
              score REAL NOT NULL,
              track_path BLOB NOT NULL,
              PRIMARY KEY (id)
            )
          ''');
          raw.execute(
            "INSERT INTO diver_tracks VALUES ('a', 'v1', 0, 500, 0.8, x'00')",
          );
          raw.execute('PRAGMA user_version = 31');
        },
      ),
    );
    addTearDown(db.close);

    expect(await _columns(db, 'diver_tracks'), contains('ended_in_doubt'));
    final rows = await db.select(db.diverTracks).get();
    expect(rows.single.endedInDoubt, isFalse);
  });

  test('the tracks are indexed by video, fresh or upgraded', () async {
    for (final db in [
      LocalCacheDatabase(NativeDatabase.memory()),
      _existing(30),
    ]) {
      addTearDown(db.close);
      final rows = await db
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'index' "
            "AND tbl_name = 'diver_tracks' AND sql LIKE '%media_id%'",
          )
          .get();
      expect(rows, hasLength(1));
    }
  });
}
