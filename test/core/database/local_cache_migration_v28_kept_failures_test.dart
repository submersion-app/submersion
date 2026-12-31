import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/local_cache_database.dart';

/// v28: downloads of offline copies that failed, with their backoff
/// (issue #5443). Never synced or backed up; losing a row costs one early
/// retry.

/// A local cache stamped [version] whose earlier tables exist (the backstop
/// creates any that are missing) but which has no failures table.
LocalCacheDatabase _existing(int version) => LocalCacheDatabase(
  NativeDatabase.memory(
    setup: (raw) => raw.execute('PRAGMA user_version = $version'),
  ),
);

Future<List<String>> _columns(LocalCacheDatabase db) async =>
    (await db.customSelect("PRAGMA table_info('kept_copy_failures')").get())
        .map((c) => c.read<String>('name'))
        .toList();

void main() {
  test('the local cache is at least version 28', () {
    final db = LocalCacheDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    expect(db.schemaVersion, greaterThanOrEqualTo(28));
  });

  test('a fresh database has the table', () async {
    final db = LocalCacheDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    expect(await _columns(db), [
      'content_hash',
      'media_id',
      'attempts',
      'error_kind',
      'error_message',
      'next_attempt_at',
      'stamps_at_failure',
      'updated_at',
    ]);
  });

  test('a version 27 database gains the table', () async {
    final db = _existing(27);
    addTearDown(db.close);

    await db
        .into(db.keptCopyFailures)
        .insert(
          KeptCopyFailuresCompanion.insert(
            contentHash: 'h1',
            mediaId: 'm1',
            errorKind: 'transient',
            stampsAtFailure: '1|',
            updatedAt: 0,
          ),
        );
    final rows = await db.select(db.keptCopyFailures).get();
    expect(rows.single.attempts, 0);
    expect(rows.single.nextAttemptAt, isNull);
  });

  test('a database stamped 28 without the table is healed', () async {
    // A colliding branch's v28 that never created this table.
    final db = _existing(28);
    addTearDown(db.close);

    expect(await _columns(db), contains('error_kind'));
  });
}
