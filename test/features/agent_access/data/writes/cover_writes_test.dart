import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' hide Dive;
import 'package:submersion/core/services/shared_library/library_edit_stamper.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';
import 'package:submersion/features/agent_access/data/writes/write_catalog.dart';
import 'package:submersion/features/agent_access/domain/agent_tool_error.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';

import '../../../../helpers/test_database.dart';
import 'child_write_harness.dart';

/// A profile that may read a shared library's sites and change none.
class _Reader extends LibraryEditStamper {
  @override
  Future<bool> mayEdit(String siteId, {String? actingDiverId}) async => false;
}

/// The photo that stands for a record (issue #5778), chosen by the app's own
/// rule for each kind of record.
void main() {
  late AppDatabase db;
  late ChildWriteHarness h;

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    h = ChildWriteHarness(db);
    await h.seed();
  });
  tearDown(() => tearDownTestDatabase());

  var counter = 0;
  Future<String> photo({
    String? dive,
    String? site,
    String? caption,
    MediaType type = MediaType.photo,
  }) async {
    final at = DateTime.utc(2024, 3, 14, 9, 40);
    counter++;
    return (await MediaRepository().createMedia(
      MediaItem(
        id: '',
        diveId: dive,
        siteId: site,
        caption: caption,
        filePath: '/photos/cover-$counter.jpg',
        originalFilename: 'IMG_$counter.jpg',
        mediaType: type,
        takenAt: at,
        createdAt: at,
        updatedAt: at,
      ),
    )).id;
  }

  Future<String> make(String entity, Map<String, Object?> fields) async =>
      (await h.run([createOp(entity, fields)])).created.single.id;

  Future<Object?> cover(String entity, String id) async =>
      (await h.one(entity, id))!['cover_media_id'];

  Future<void> choose(String entity, String id, String? media) => h.run([
    updateOp(entity, id, {'cover_media_id': media}),
  ]);

  Future<PlanBlock?> blockOf(String entity, String id, String? media) async =>
      (await h.preview([
        updateOp(entity, id, {'cover_media_id': media}),
      ])).items.single.block;

  /// Row [id] of [table] without its cover and its save stamps.
  Future<Map<String, Object?>> rest(String table, String id) async {
    final row = await db
        .customSelect(
          'SELECT * FROM $table WHERE id = ?',
          variables: [Variable.withString(id)],
        )
        .getSingle();
    return {
      for (final MapEntry(:key, :value) in row.data.entries)
        if (!const {'cover_media_id', 'updated_at', 'hlc'}.contains(key))
          key: value,
    };
  }

  group('a site', () {
    late String site;

    setUp(() async => site = await make('sites', {'name': 'Salt Pier'}));

    test('takes a photo of its own, and null clears it', () async {
      final own = await photo(site: site);

      await choose('sites', site, own);
      expect(await cover('sites', site), own);

      await choose('sites', site, null);
      expect(await cover('sites', site), isNull);
    });

    test('takes a photo of a dive there', () async {
      await h.run([
        {
          ...updateOp('dives', 'd1', const {}),
          'relations': {
            'site': {
              'set': [site],
            },
          },
        },
      ]);
      final there = await photo(dive: 'd1');

      await choose('sites', site, there);

      expect(await cover('sites', site), there);
    });

    test('is refused another site\'s photo', () async {
      final other = await make('sites', {'name': 'Hilma Hooker'});
      final block = await blockOf('sites', site, await photo(site: other));
      expect(block?.reason, BlockReason.invalidValue);
      expect(block?.detail, startsWith('cover_media_id: '));
    });

    test('is refused an id nothing has', () async {
      final block = await blockOf('sites', site, 'no-such-photo');
      expect(block?.reason, BlockReason.unknownReference);
    });

    test('has no cover to choose while it is being created', () async {
      final loose = await photo();
      final plan = await h.preview([
        createOp('sites', {'name': 'New', 'cover_media_id': loose}),
      ]);
      expect(plan.items.single.block?.reason, BlockReason.notPermitted);
    });

    test('a cover whose photo is gone is cleared or replaced', () async {
      final own = await photo(site: site);
      Future<void> goneCover() => db.customStatement(
        "UPDATE dive_sites SET cover_media_id = 'gone' WHERE id = ?",
        [site],
      );

      await goneCover();
      await choose('sites', site, own);
      expect(await cover('sites', site), own);

      await goneCover();
      await choose('sites', site, null);
      expect(await cover('sites', site), isNull);
    });

    test('a photo the set takes away first writes nothing', () async {
      await h.run([
        {
          ...updateOp('dives', 'd1', const {}),
          'relations': {
            'site': {
              'set': [site],
            },
          },
        },
      ]);
      final there = await photo(dive: 'd1');
      final plan = await h.preview([
        updateOp('media', there, {'dive_id': null}),
        updateOp('sites', site, {'cover_media_id': there}),
      ]);

      await expectLater(
        h.apply(plan),
        throwsA(
          isA<AgentToolException>()
              .having((e) => e.code, 'code', AgentToolErrorCode.writeRefused)
              .having((e) => e.message, 'message', contains('cover_media_id')),
        ),
      );

      expect(await cover('sites', site), isNull);
      expect((await h.one('media', there))!['dive_id'], 'd1');
    });

    // The site save would store the blank website as none.
    test('a cover alone does not save the rest of the site', () async {
      await db.customStatement(
        "UPDATE dive_sites SET website = '  ' WHERE id = ?",
        [site],
      );
      final before = await rest('dive_sites', site);

      await choose('sites', site, await photo(site: site));

      expect(await rest('dive_sites', site), before);
    });

    test('a plan names the photo by its caption, else its file', () async {
      final captioned = await photo(site: site, caption: 'Turtle');
      final bare = await photo(site: site);

      Future<Map<String, String>> names(String id) async => (await h.preview([
        updateOp('sites', site, {'cover_media_id': id}),
      ])).items.single.names;

      expect((await names(captioned))[captioned], 'Turtle');
      expect((await names(bare))[bare], 'IMG_$counter.jpg');
    });

    test('a revert puts the old cover back', () async {
      final first = await photo(site: site);
      final second = await photo(site: site);
      await choose('sites', site, first);
      final change = await h.run([
        updateOp('sites', site, {'cover_media_id': second}),
      ]);

      await h.revert(change);

      expect(await cover('sites', site), first);
    });

    // In the app a shared library site's cover is the reader's own.
    test('a library reader chooses the cover and nothing else', () async {
      final own = await photo(site: site);
      await db.customStatement(
        "UPDATE dive_sites SET shared_library_id = 'lib-1' WHERE id = ?",
        [site],
      );
      await db.customStatement('DELETE FROM sync_records');
      h = ChildWriteHarness(
        db,
        catalog: (r) => WriteCatalog(r, stamper: _Reader()),
      );

      await choose('sites', site, own);

      expect(await cover('sites', site), own);
      final pending = await db
          .customSelect(
            "SELECT record_id FROM sync_records WHERE entity_type = 'diveSites'",
          )
          .get();
      expect(pending, isEmpty);
      final refused = await h.preview([
        updateOp('sites', site, {'cover_media_id': null, 'altitude_m': 10}),
      ]);
      expect(refused.items.single.block?.reason, BlockReason.notPermitted);
    });
  });
}
