import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/local_cache_database.dart';

/// v29: each photo's check for divers and the divers it found (issue
/// #5887). Never synced or backed up; losing a row costs one diver check.

/// A local cache stamped [version] whose earlier tables exist (the backstop
/// creates any that are missing) but which has no diver tables.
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
  test('the local cache is at least version 29', () {
    final db = LocalCacheDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    expect(db.schemaVersion, greaterThanOrEqualTo(29));
  });

  test('a fresh database has both tables', () async {
    final db = LocalCacheDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    expect(await _columns(db, 'diver_checks'), [
      'media_id',
      'people_detector_id',
      'checked_at',
    ]);
    expect(await _columns(db, 'diver_marks'), [
      'id',
      'media_id',
      'rank',
      'box_x',
      'box_y',
      'box_width',
      'box_height',
      'score',
    ]);
  });

  test('a version 28 database gains both tables', () async {
    final db = _existing(28);
    addTearDown(db.close);

    await db
        .into(db.diverChecks)
        .insert(
          DiverChecksCompanion.insert(
            mediaId: 'm1',
            peopleDetectorId: 'p1',
            checkedAt: 0,
          ),
        );
    expect(await db.select(db.diverChecks).get(), hasLength(1));
    expect(await db.select(db.diverMarks).get(), isEmpty);
  });

  test('the marks are indexed by photo, fresh or upgraded', () async {
    for (final db in [
      LocalCacheDatabase(NativeDatabase.memory()),
      _existing(28),
    ]) {
      addTearDown(db.close);
      final rows = await db
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'index' "
            "AND tbl_name = 'diver_marks' AND sql LIKE '%media_id%'",
          )
          .get();
      expect(rows, hasLength(1));
    }
  });

  test('a database stamped 29 without the tables is healed', () async {
    // A colliding branch's v29 that never created these tables.
    final db = _existing(29);
    addTearDown(db.close);

    expect(await _columns(db, 'diver_checks'), contains('people_detector_id'));
    expect(await _columns(db, 'diver_marks'), contains('score'));
  });
}
