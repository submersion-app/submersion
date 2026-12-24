import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/local_cache_database.dart';

/// v30: the last forecast fetched for each place, for the site weather card
/// (issue #6022). Never synced or backed up; losing a row costs one request.

/// A local cache stamped [version] whose earlier tables exist (the backstop
/// creates any that are missing) but which has no forecast table.
LocalCacheDatabase _existing(int version) => LocalCacheDatabase(
  NativeDatabase.memory(
    setup: (raw) => raw.execute('PRAGMA user_version = $version'),
  ),
);

/// Each column with its type, whether it is required and its place in the
/// key, so the backstop's SQL is held to the class.
Future<List<(String, String, int, int)>> _columns(
  LocalCacheDatabase db,
) async =>
    (await db.customSelect("PRAGMA table_info('site_forecast_cache')").get())
        .map(
          (c) => (
            c.read<String>('name'),
            c.read<String>('type'),
            c.read<int>('notnull'),
            c.read<int>('pk'),
          ),
        )
        .toList();

const _expected = [
  ('source', 'TEXT', 1, 1),
  ('coord_key', 'TEXT', 1, 2),
  ('body', 'TEXT', 1, 0),
  ('fetched_at', 'INTEGER', 1, 0),
];

void main() {
  test('the local cache is at least version 30', () {
    final db = LocalCacheDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    expect(db.schemaVersion, greaterThanOrEqualTo(30));
  });

  test('a fresh database has the table', () async {
    final db = LocalCacheDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    expect(await _columns(db), _expected);
  });

  test('a version 29 database gains the table', () async {
    final db = _existing(29);
    addTearDown(db.close);

    await db
        .into(db.siteForecastCache)
        .insert(
          SiteForecastCacheCompanion.insert(
            source: 'weather',
            coordKey: '1.000,2.000',
            body: '{}',
            fetchedAt: 5,
          ),
        );
    final row = await db.select(db.siteForecastCache).getSingle();
    expect(row.fetchedAt, 5);
    expect(await _columns(db), _expected);
  });

  test('a database stamped 30 without the table is healed', () async {
    // A colliding branch's v30 that never created this table.
    final db = _existing(30);
    addTearDown(db.close);

    expect(await _columns(db), _expected);
  });
}
