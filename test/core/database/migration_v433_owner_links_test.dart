import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/legacy_owner_columns.dart';
import 'package:submersion/core/database/owner_link_identity.dart';

/// v433 (issue #5272): a photo, video or document can belong to many
/// records. The rung moves each single owner column into a link row with a
/// derived id, leaves the old column null, and never brings back a link
/// some device already removed.
void main() {
  Future<File> databaseAt(
    int userVersion,
    Future<void> Function(AppDatabase db) seed,
  ) async {
    final dir = Directory.systemTemp.createTempSync('v433_owner_links');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File(p.join(dir.path, 'submersion.db'));
    final db = AppDatabase(
      NativeDatabase(file, setup: registerAppSqlFunctions),
    );
    addTearDown(db.close);
    await db.customStatement(
      "INSERT INTO divers (id, name, is_default, created_at, updated_at) "
      "VALUES ('diver', 'Ana', 1, 0, 0)",
    );
    await db.customStatement(
      "INSERT INTO dives (id, dive_date_time, created_at, updated_at) VALUES ('d1', 0, 0, 0)",
    );
    await db.customStatement(
      "INSERT INTO dive_sites (id, name, created_at, updated_at) VALUES ('s1', 's1', 0, 0)",
    );
    // A library below v433 has no owner-column triggers yet.
    for (final trigger in const [
      'media_owner_fold_i',
      'media_owner_fold_u',
      'documents_owner_fold_i',
      'documents_owner_fold_u',
    ]) {
      await db.customStatement('DROP TRIGGER IF EXISTS $trigger');
    }
    await seed(db);
    await db.customStatement('PRAGMA user_version = $userVersion');
    await db.close();
    return file;
  }

  AppDatabase reopen(File file) {
    final db = AppDatabase(
      NativeDatabase(file, setup: registerAppSqlFunctions),
    );
    addTearDown(db.close);
    return db;
  }

  Future<List<Map<String, Object?>>> rows(AppDatabase db, String sql) async => [
    for (final r in await db.customSelect(sql).get()) r.data,
  ];

  Future<void> insertMedia(
    AppDatabase db,
    String id, {
    String? diveId,
    String? siteId,
  }) => db.customStatement(
    'INSERT INTO media (id, dive_id, site_id, file_path, created_at, '
    'updated_at) VALUES (?, ?, ?, ?, 1, 1)',
    [id, diveId, siteId, '/p/$id.jpg'],
  );

  test('v433 is in the ladder and is the sync floor', () {
    expect(AppDatabase.currentSchemaVersion, greaterThanOrEqualTo(433));
    expect(AppDatabase.migrationVersions, contains(433));
    // The floor moved on to 442 with trips without dates (#5287); this
    // rung raised it to at least 433.
    expect(
      AppDatabase.minimumCompatibleSchemaVersion,
      greaterThanOrEqualTo(433),
    );
  });

  test('v433 moves each media owner column into one link', () async {
    final db = reopen(
      await databaseAt(
        429,
        (db) => insertMedia(db, 'm1', diveId: 'd1', siteId: 's1'),
      ),
    );

    final links = await rows(
      db,
      'SELECT id, media_id, dive_id, site_id, hlc FROM media_owner_links '
      'ORDER BY id',
    );
    expect(links.map((l) => l['id']).toSet(), {
      mediaOwnerLinkId('m1', 'dive', 'd1'),
      mediaOwnerLinkId('m1', 'site', 's1'),
    });
    expect(links.every((l) => l['media_id'] == 'm1'), isTrue);
    // Unstamped, so the next sync's HLC backfill publishes them.
    expect(links.every((l) => l['hlc'] == null), isTrue);
    expect(await rows(db, 'SELECT dive_id, site_id FROM media'), [
      {'dive_id': null, 'site_id': null},
    ]);
  });

  // A library that reached v434 on a build without this rung skipped it:
  // the open-time backstop folds its owners all the same.
  test(
    'a library at v434 that skipped v433 has its owners folded on open',
    () async {
      final db = reopen(
        await databaseAt(434, (db) => insertMedia(db, 'm1', diveId: 'd1')),
      );

      expect(
        await rows(db, 'SELECT media_id, dive_id FROM media_owner_links'),
        [
          {'media_id': 'm1', 'dive_id': 'd1'},
        ],
      );
      expect(await rows(db, 'SELECT dive_id FROM media'), [
        {'dive_id': null},
      ]);
    },
  );

  test('v433 moves a document owner column into one link', () async {
    final db = reopen(
      await databaseAt(
        429,
        (db) => db.customStatement(
          'INSERT INTO documents (id, diver_id, site_id, type, created_at, '
          "updated_at) VALUES ('x1', 'diver', 's1', 'permit', 1, 1)",
        ),
      ),
    );

    expect(
      await rows(
        db,
        'SELECT id, document_id, site_id FROM document_owner_links',
      ),
      [
        {
          'id': documentOwnerLinkId('x1', 'site', 's1'),
          'document_id': 'x1',
          'site_id': 's1',
        },
      ],
    );
    expect(await rows(db, 'SELECT site_id FROM documents'), [
      {'site_id': null},
    ]);
  });

  test('v433 skips a link whose id has a tombstone', () async {
    final db = reopen(
      await databaseAt(429, (db) async {
        await insertMedia(db, 'm1', diveId: 'd1');
        await db.customStatement(
          'INSERT INTO deletion_log (id, entity_type, record_id, deleted_at) '
          "VALUES ('t1', 'mediaOwnerLinks', ?, 1)",
          [mediaOwnerLinkId('m1', 'dive', 'd1')],
        );
      }),
    );

    expect(await rows(db, 'SELECT id FROM media_owner_links'), isEmpty);
    expect(await rows(db, 'SELECT dive_id FROM media'), [
      {'dive_id': null},
    ]);
  });

  test('v433 skips an owner that no longer exists', () async {
    final db = reopen(
      await databaseAt(429, (db) async {
        await db.customStatement('PRAGMA foreign_keys = OFF');
        await insertMedia(db, 'm1', diveId: 'gone');
        await db.customStatement('PRAGMA foreign_keys = ON');
      }),
    );

    expect(await rows(db, 'SELECT id FROM media_owner_links'), isEmpty);
    expect(await rows(db, 'SELECT dive_id FROM media'), [
      {'dive_id': null},
    ]);
  });

  // An install upgraded through ALTER TABLE has media.trip_id with no
  // foreign key. A trip a sync has not brought yet is kept there, open
  // after open, for the apply that brings it to fold (issue #5719).
  test('a missing owner in a column with no foreign key is kept', () async {
    final db = reopen(
      await databaseAt(AppDatabase.currentSchemaVersion, (db) async {
        final before = await rows(
          db,
          "SELECT sql FROM sqlite_master WHERE type = 'table' "
          "AND name = 'media'",
        );
        await db.customStatement('PRAGMA writable_schema = ON');
        await db.customStatement(
          "UPDATE sqlite_master SET sql = replace(sql, "
          "' REFERENCES trips (id) ON DELETE SET NULL', '') "
          "WHERE type = 'table' AND name = 'media'",
        );
        await db.customStatement('PRAGMA writable_schema = OFF');
        final after = await rows(
          db,
          "SELECT sql FROM sqlite_master WHERE type = 'table' "
          "AND name = 'media'",
        );
        // The fixture must really have dropped the key.
        expect(after.single['sql'], isNot(before.single['sql']));
        // This connection still holds the old schema; the reopen reads
        // the edited one.
        await db.customStatement('PRAGMA foreign_keys = OFF');
        await insertMedia(db, 'm1');
        await db.customStatement(
          "UPDATE media SET trip_id = 'later' WHERE id = 'm1'",
        );
        // A trip some device deleted never arrives: its column goes, as
        // the foreign-key repair drops a hold on a tombstoned parent.
        await db.customStatement(
          'INSERT INTO deletion_log (id, entity_type, record_id, deleted_at) '
          "VALUES ('t-gone', 'trips', 'gone', 1)",
        );
        await insertMedia(db, 'm2');
        await db.customStatement(
          "UPDATE media SET trip_id = 'gone' WHERE id = 'm2'",
        );
        await db.customStatement('PRAGMA foreign_keys = ON');
      }),
    );

    expect(await rows(db, 'SELECT id FROM media_owner_links'), isEmpty);
    expect(await rows(db, 'SELECT id, trip_id FROM media ORDER BY id'), [
      {'id': 'm1', 'trip_id': 'later'},
      {'id': 'm2', 'trip_id': null},
    ]);
  });

  // A partial schema (a migration fixture) can lack an old owner column
  // the early exit probes: it reads as set, and the fold goes on over the
  // columns there are.
  test('the arrived-owner fold runs on a schema without a column', () async {
    final db = reopen(
      await databaseAt(AppDatabase.currentSchemaVersion, (_) async {}),
    );
    for (final trigger in const [
      'media_owner_fold_i',
      'media_owner_fold_u',
      'change_log_trg_media_i',
      'change_log_trg_media_u',
      'change_log_trg_media_d',
    ]) {
      await db.customStatement('DROP TRIGGER IF EXISTS $trigger');
    }
    await db.customStatement('DROP INDEX IF EXISTS idx_media_dive_center_id');
    await db.customStatement('ALTER TABLE media DROP COLUMN dive_center_id');
    await insertMedia(db, 'm1');

    expect(await foldArrivedLegacyOwners(db), 0);
  });

  test('v433 drops the per-owner asset unique indexes', () async {
    final db = reopen(await databaseAt(429, (_) async {}));

    final names = [
      for (final r in await rows(
        db,
        "SELECT name FROM sqlite_master WHERE type = 'index' AND "
        "name IN ('idx_media_asset_dive_unique', 'idx_media_asset_site_unique')",
      ))
        r['name'],
    ];
    expect(names, isEmpty);
  });

  test('writing an old owner column after v433 makes a link', () async {
    final db = reopen(await databaseAt(429, (_) async {}));

    await insertMedia(db, 'm2', diveId: 'd1');
    await db.customStatement("UPDATE media SET site_id = 's1' WHERE id = 'm2'");

    expect(
      (await rows(
        db,
        'SELECT id FROM media_owner_links ORDER BY id',
      )).map((r) => r['id']),
      [
        mediaOwnerLinkId('m2', 'dive', 'd1'),
        mediaOwnerLinkId('m2', 'site', 's1'),
      ],
    );
    expect(
      await rows(db, "SELECT dive_id, site_id FROM media WHERE id = 'm2'"),
      [
        {'dive_id': null, 'site_id': null},
      ],
    );
  });

  // Issue #5719: an install that made the first trigger body, whose
  // INSERT OR IGNORE gave way to an upsert's ABORT, gets this build's body
  // when it next opens.
  test('an earlier fold trigger is replaced on open', () async {
    final db = reopen(
      await databaseAt(AppDatabase.currentSchemaVersion, (db) async {
        await db.customStatement(
          'CREATE TRIGGER documents_owner_fold_u AFTER UPDATE OF trip_id '
          'ON documents WHEN NEW.trip_id IS NOT NULL BEGIN SELECT 1; END',
        );
      }),
    );

    final stored = await rows(
      db,
      "SELECT sql FROM sqlite_master WHERE type = 'trigger' "
      "AND name = 'documents_owner_fold_u'",
    );
    expect(stored, hasLength(1));
    expect(
      stored.single['sql'],
      contains('NOT EXISTS (SELECT 1 FROM document_owner_links'),
    );
  });

  test('a current fold trigger pair is left as it is', () async {
    final db = reopen(
      await databaseAt(AppDatabase.currentSchemaVersion, (_) async {}),
    );
    // Opens the database, which installs the current pair.
    await rows(db, 'SELECT 1');
    Future<int> schemaVersion() async =>
        (await rows(db, 'PRAGMA schema_version')).single.values.single as int;
    final before = await schemaVersion();

    await assertLegacyOwnerTriggers(db);

    // Any drop or create would have bumped the schema cookie.
    expect(await schemaVersion(), before);
  });

  test('an upsert of a row already folded keeps its one link', () async {
    final db = reopen(
      await databaseAt(
        429,
        (db) => db.customStatement(
          'INSERT INTO documents (id, diver_id, site_id, type, created_at, '
          "updated_at) VALUES ('x1', 'diver', 's1', 'permit', 1, 1)",
        ),
      ),
    );

    await db.customStatement(
      'INSERT INTO documents (id, diver_id, site_id, type, created_at, '
      "updated_at) VALUES ('x1', 'diver', 's1', 'permit', 1, 2) "
      'ON CONFLICT (id) DO UPDATE SET site_id = excluded.site_id, '
      'updated_at = excluded.updated_at',
    );

    expect(await rows(db, 'SELECT id FROM document_owner_links'), [
      {'id': documentOwnerLinkId('x1', 'site', 's1')},
    ]);
    expect(await rows(db, 'SELECT site_id FROM documents'), [
      {'site_id': null},
    ]);
  });

  test('a link to the same owner is made once', () async {
    final db = reopen(
      await databaseAt(429, (db) => insertMedia(db, 'm1', diveId: 'd1')),
    );

    await expectLater(
      db.customStatement(
        'INSERT INTO media_owner_links (id, media_id, dive_id, created_at) '
        "VALUES ('other', 'm1', 'd1', 1)",
      ),
      throwsA(anything),
    );
  });
}
