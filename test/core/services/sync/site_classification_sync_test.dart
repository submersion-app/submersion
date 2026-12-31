import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';

import '../../../helpers/changeset_test_helpers.dart';
import '../../../helpers/fake_cloud_storage_provider.dart';
import '../../../helpers/test_database.dart';

/// Sync of dive site types and the two site classification junctions
/// (issue #1765).
void main() {
  late AppDatabase db;
  late SyncDataSerializer serializer;

  setUp(() async {
    db = await setUpTestDatabase();
    serializer = SyncDataSerializer();
    await db.customStatement(
      "INSERT INTO dive_sites (id, name, created_at, updated_at) "
      "VALUES ('s1', 'Site', 0, 0)",
    );
  });

  tearDown(tearDownTestDatabase);

  test('custom site types export; built-ins never do', () async {
    await db.customStatement(
      "INSERT INTO site_types (id, name, is_built_in, sort_order, "
      "created_at, updated_at) VALUES ('mine', 'Mine', 0, 100, 1, 1)",
    );

    final changeset = await serializer.exportData(
      deviceId: 'dev-a',
      deletions: const [],
    );
    final exported = changeset.data.siteTypes.map((r) => r['id']).toList();
    expect(exported, ['mine']);
  });

  test('a custom site type from a peer applies and updates in place', () async {
    await serializer.upsertRecord('siteTypes', {
      'id': 'mine',
      'diverId': null,
      'name': 'Mine',
      'isBuiltIn': false,
      'sortOrder': 100,
      'createdAt': 1,
      'updatedAt': 1,
      'hlc': null,
    });
    final json = await serializer.fetchRecord('siteTypes', 'mine');
    expect(json?['name'], 'Mine');

    await serializer.upsertRecord('siteTypes', {
      ...json!,
      'name': 'Old mine',
      'updatedAt': 2,
    });
    final rows = await (db.select(
      db.siteTypes,
    )..where((t) => t.id.equals('mine'))).get();
    expect(rows.single.name, 'Old mine');
  });

  test("a site type's tombstone takes the type's links with it", () async {
    await db.customStatement(
      "INSERT INTO site_types (id, name, is_built_in, sort_order, "
      "created_at, updated_at) VALUES ('mine_1a2b3c4d', 'Mine', 0, 100, 1, 1)",
    );
    await db.customStatement(
      "INSERT INTO site_site_types (id, site_id, site_type_id, created_at) "
      "VALUES ('gone', 's1', 'mine_1a2b3c4d', 1), ('kept', 's1', 'lake', 2)",
    );

    await serializer.deleteRecord('siteTypes', 'mine_1a2b3c4d');

    final links = await db.select(db.siteSiteTypes).get();
    expect(links.map((l) => l.id), ['kept']);
    expect(await serializer.fetchRecord('siteTypes', 'mine_1a2b3c4d'), isNull);
  });

  test('a tombstone naming a built-in type is ignored', () async {
    await db.customStatement(
      "INSERT INTO site_site_types (id, site_id, site_type_id, created_at) "
      "VALUES ('link', 's1', 'wreck', 1)",
    );

    await serializer.deleteRecord('siteTypes', 'wreck');

    expect((await db.select(db.siteSiteTypes).get()).single.id, 'link');
    expect(await serializer.fetchRecord('siteTypes', 'wreck'), isNotNull);
  });

  test('a site junction row round-trips through fetch and upsert', () async {
    await db.customStatement(
      "INSERT INTO site_site_types (id, site_id, site_type_id, created_at) "
      "VALUES ('j1', 's1', 'wreck', 5)",
    );
    final json = await serializer.fetchRecord('siteSiteTypes', 'j1');
    expect(json, isNotNull);
    expect(await serializer.recordIdsFor('siteSiteTypes'), contains('j1'));

    await serializer.deleteRecord('siteSiteTypes', 'j1');
    expect(await serializer.fetchRecord('siteSiteTypes', 'j1'), isNull);
    await serializer.upsertRecord('siteSiteTypes', json!);

    final rows = await db.select(db.siteSiteTypes).get();
    expect(rows.single.siteTypeId, 'wreck');
  });

  test(
    'a duplicate junction pair from a peer applies without throwing',
    () async {
      await db.customStatement(
        "INSERT INTO site_site_types (id, site_id, site_type_id, created_at) "
        "VALUES ('local', 's1', 'lake', 1)",
      );

      await serializer.upsertRecords('siteSiteTypes', [
        {
          'id': 'peer',
          'siteId': 's1',
          'siteTypeId': 'lake',
          'createdAt': 2,
          'hlc': null,
        },
      ]);
      await serializer.upsertRecord('siteSiteTypes', {
        'id': 'peer2',
        'siteId': 's1',
        'siteTypeId': 'lake',
        'createdAt': 3,
        'hlc': null,
      });

      final rows = await db.select(db.siteSiteTypes).get();
      expect(rows.map((r) => r.id), ['local']);
    },
  );

  test(
    'a site tag row round-trips and dedupes like the dive junction',
    () async {
      // applies_to_sites, or the incoming links are refused as links for a
      // scope the tag does not cover (issue #2003).
      await db.customStatement(
        "INSERT INTO tags (id, name, created_at, updated_at, "
        "applies_to_sites) VALUES ('t1', 'To try', 1, 1, 1)",
      );
      await serializer.upsertRecords('siteTags', [
        {'id': 'a', 'siteId': 's1', 'tagId': 't1', 'createdAt': 1, 'hlc': null},
        {'id': 'b', 'siteId': 's1', 'tagId': 't1', 'createdAt': 2, 'hlc': null},
      ]);

      final links = await db.select(db.siteTags).get();
      expect(links.map((r) => r.id), ['a']);
      expect(await serializer.fetchRecord('siteTags', 'a'), isNotNull);
    },
  );

  test('site tag rows follow a tag folded into a same-name rival', () async {
    await db.customStatement(
      "INSERT INTO tags (id, name, created_at, updated_at, "
      "applies_to_dives, applies_to_sites) "
      "VALUES ('aaa', 'To try', 1, 1, 1, 0)",
    );
    // A peer's tag of the same name folds into the local survivor 'aaa'.
    await serializer.upsertRecord('tags', {
      'id': 'zzz',
      'diverId': null,
      'name': 'to try',
      'color': null,
      'createdAt': 2,
      'updatedAt': 2,
      'hlc': null,
      'appliesToDives': false,
      'appliesToSites': true,
    });
    await serializer.upsertRecord('siteTags', {
      'id': 'st1',
      'siteId': 's1',
      'tagId': 'zzz',
      'createdAt': 3,
      'hlc': null,
    });

    final links = await db.select(db.siteTags).get();
    expect(links.single.tagId, 'aaa');
    final tag = await (db.select(
      db.tags,
    )..where((t) => t.id.equals('aaa'))).getSingle();
    expect(tag.appliesToSites, isTrue, reason: 'the fold keeps both scopes');
    expect(tag.appliesToDives, isTrue);
  });

  test(
    'a local site tag on a folded tag is repointed to the survivor',
    () async {
      await db.customStatement(
        "INSERT INTO tags (id, name, created_at, updated_at, "
        "applies_to_dives, applies_to_sites) "
        "VALUES ('zzz', 'Avoid', 1, 1, 0, 1)",
      );
      await db.customStatement(
        "INSERT INTO site_tags (id, site_id, tag_id, created_at) "
        "VALUES ('st1', 's1', 'zzz', 1)",
      );
      // A peer's same-name tag with a lower id wins the fold. The fold repoints
      // the link before the survivor row is written, so this runs inside the
      // deferred-FK transaction every real merge uses.
      await serializer.applyInDeferredFkTransaction(
        () => serializer.upsertRecord('tags', {
          'id': 'aaa',
          'diverId': null,
          'name': 'avoid',
          'color': null,
          'createdAt': 2,
          'updatedAt': 2,
          'hlc': null,
          'appliesToDives': true,
          'appliesToSites': false,
        }),
      );

      final links = await db.select(db.siteTags).get();
      expect(links.single.tagId, 'aaa');
      final tag = await (db.select(
        db.tags,
      )..where((t) => t.id.equals('aaa'))).getSingle();
      expect(tag.appliesToSites, isTrue);
    },
  );

  // Whichever tag the kept link was on: a device that meets both links after
  // the fold settles them by id, and has to end on the same one.
  for (final (local, peer) in [('link-a', 'link-b'), ('link-b', 'link-a')]) {
    test('a site that carries both folded tags keeps the lower link id '
        '(here $local, peer $peer)', () async {
      await db.customStatement(
        "INSERT INTO tags (id, name, created_at, updated_at, "
        "applies_to_dives, applies_to_sites) "
        "VALUES ('zzz', 'Avoid', 1, 1, 0, 1)",
      );
      await db.customStatement(
        "INSERT INTO site_tags (id, site_id, tag_id, created_at) "
        "VALUES ('$local', 's1', 'zzz', 1)",
      );
      await serializer.applyInDeferredFkTransaction(() async {
        // The peer's link to its own tag lands first (FKs are deferred), so
        // when the tag folds, s1 is already tagged with the survivor.
        await db.customStatement(
          "INSERT INTO site_tags (id, site_id, tag_id, created_at) "
          "VALUES ('$peer', 's1', 'aaa', 2)",
        );
        await serializer.upsertRecord('tags', {
          'id': 'aaa',
          'diverId': null,
          'name': 'avoid',
          'color': null,
          'createdAt': 2,
          'updatedAt': 2,
          'hlc': null,
          'appliesToDives': false,
          'appliesToSites': true,
        });
      });

      final links = await db.select(db.siteTags).get();
      expect(links.map((r) => (r.id, r.tagId)), [('link-a', 'aaa')]);
      final deletions = await db.select(db.deletionLog).get();
      expect(deletions.map((d) => (d.entityType, d.recordId)), [
        ('siteTags', 'link-b'),
      ], reason: 'a new device would read the dropped id back');
    });
  }

  test('an incremental changeset carries only changed sites\' links', () async {
    const oldHlc = '2026-07-01T00:00:00.000Z-0000-peer';
    const newHlc = '2026-08-01T00:00:00.000Z-0000-peer';
    await db.customStatement(
      "UPDATE dive_sites SET hlc = '$oldHlc' WHERE id = 's1'",
    );
    await db.customStatement(
      "INSERT INTO dive_sites (id, name, created_at, updated_at, hlc) "
      "VALUES ('s2', 'Changed', 0, 0, '$newHlc')",
    );
    await db.customStatement(
      "INSERT INTO tags (id, name, created_at, updated_at, "
      "applies_to_dives, applies_to_sites) "
      "VALUES ('t1', 'To try', 1, 1, 0, 1)",
    );
    for (final site in ['s1', 's2']) {
      await db.customStatement(
        "INSERT INTO site_site_types (id, site_id, site_type_id, created_at) "
        "VALUES ('type-$site', '$site', 'wreck', 1)",
      );
      await db.customStatement(
        "INSERT INTO site_tags (id, site_id, tag_id, created_at) "
        "VALUES ('tag-$site', '$site', 't1', 1)",
      );
    }

    final changeset = await serializer.exportChangeset(
      deviceId: 'dev-a',
      hlcWatermark: oldHlc,
      deletions: const [],
    );

    expect(changeset.data.siteSiteTypes.map((r) => r['id']), ['type-s2']);
    expect(changeset.data.siteTags.map((r) => r['id']), ['tag-s2']);
  });

  group('older peers', () {
    late FakeCloudStorageProvider cloud;

    setUp(() => cloud = FakeCloudStorageProvider());

    SyncPayload payloadOf(SyncData data) {
      final checksum = sha256
          .convert(utf8.encode(jsonEncode(data.toJson())))
          .toString();
      return SyncPayload(
        version: syncFormatVersion,
        exportedAt: 9000,
        deviceId: 'peer-dev',
        checksum: checksum,
        data: data,
        deletions: const {},
      );
    }

    test(
      'a tag row from an older peer (no scope keys) keeps the local scope',
      () async {
        await db.customStatement(
          "INSERT INTO tags (id, name, created_at, updated_at, "
          "applies_to_dives, applies_to_sites, hlc) "
          "VALUES ('t1', 'To try', 1, 1, 0, 1, "
          "'2026-01-01T00:00:00.000Z-0000-deva')",
        );

        // The peer renamed the tag on a v211 build: its row has no
        // appliesTo* keys and a newer clock, so it wins the merge.
        final olderPeerRow = <String, dynamic>{
          'id': 't1',
          'diverId': null,
          'name': 'To try soon',
          'color': null,
          'createdAt': 1,
          'updatedAt': 9,
          'hlc': '2026-09-01T00:00:00.000Z-0000-devb',
        };
        await seedPeerBaseFromPayload(
          cloud,
          'peer-dev',
          payloadOf(SyncData(tags: [olderPeerRow])),
        );

        final result = await SyncService(
          syncRepository: SyncRepository(),
          serializer: SyncDataSerializer(),
          cloudProvider: cloud,
        ).performSync();
        expect(result.status, isNot(SyncResultStatus.error));

        final tag = await (db.select(
          db.tags,
        )..where((t) => t.id.equals('t1'))).getSingle();
        expect(tag.name, 'To try soon');
        expect(tag.appliesToSites, isTrue);
        expect(tag.appliesToDives, isFalse);
      },
    );
  });
}
