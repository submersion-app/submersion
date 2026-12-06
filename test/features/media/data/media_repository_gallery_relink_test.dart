import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/picker_copy_relinker.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';

import '../../../helpers/test_database.dart';
import 'repositories/species_photo_fixtures.dart';

const _cachePath =
    '/data/user/0/app.submersion/cache/file_picker/1733/VID_1.mp4';

/// A row whose file was file_picker's cache copy, found again in the photo
/// library, is moved onto the library asset in place (issue #5400).
void main() {
  late AppDatabase db;
  late String id;
  final repo = MediaRepository();

  Future<Map<String, Object?>> row() async {
    final r = await db
        .customSelect(
          'SELECT source_type, platform_asset_id, local_path, bookmark_ref, '
          'file_path, is_orphaned, caption, hlc, verify_facts_hlc '
          'FROM media WHERE id = ?',
          variables: [Variable.withString(id)],
        )
        .getSingle();
    return r.data;
  }

  setUp(() async {
    db = await setUpTestDatabase();
    id = (await repo.createMedia(
      MediaItem(
        id: '',
        diveId: null,
        mediaType: MediaType.video,
        sourceType: MediaSourceType.localFile,
        localPath: _cachePath,
        filePath: _cachePath,
        originalFilename: 'VID_1.mp4',
        caption: 'Turtle at the wreck',
        takenAt: DateTime(2026, 12, 3),
        createdAt: DateTime(2026, 12, 3),
        updatedAt: DateTime(2026, 12, 3),
      ),
    )).id;
    await db.customStatement('UPDATE media SET is_orphaned = 1 WHERE id = ?', [
      id,
    ]);
  });
  tearDown(() async {
    await tearDownTestDatabase();
    SyncClock.instance.reset();
  });

  test('points the row at the asset and keeps everything else', () async {
    final before = await row();
    await Future<void>.delayed(const Duration(milliseconds: 2));

    final moved = await repo.relinkToGalleryAsset(
      id,
      assetId: '42',
      fromPath: _cachePath,
    );

    final after = await row();
    expect(moved, isTrue);
    expect(after['source_type'], MediaSourceType.platformGallery.name);
    expect(after['platform_asset_id'], '42');
    expect(after['local_path'], isNull);
    expect(after['bookmark_ref'], isNull);
    expect(after['file_path'], '');
    // Found again, so no longer missing.
    expect(after['is_orphaned'], 0);
    expect(after['caption'], 'Turtle at the wreck');
    // The pointer edit syncs, and restates the verification facts with it.
    expect(
      (after['hlc'] as String).compareTo(before['hlc'] as String),
      greaterThan(0),
    );
    expect(after['verify_facts_hlc'], after['hlc']);
  });

  test('leaves a row that is no longer a local file alone', () async {
    // Relinked meanwhile (by another tile's read, or by the diver): the
    // search that found this asset is stale.
    await db.customStatement(
      "UPDATE media SET source_type = 'platformGallery', "
      "platform_asset_id = '7', local_path = NULL WHERE id = ?",
      [id],
    );

    final moved = await repo.relinkToGalleryAsset(
      id,
      assetId: '42',
      fromPath: _cachePath,
    );

    expect(moved, isFalse);
    expect((await row())['platform_asset_id'], '7');
  });

  test('leaves a row repointed at another file alone', () async {
    // Repaired meanwhile to a file the diver chose: still a local file, but
    // no longer the picker copy the search was for.
    await db.customStatement(
      "UPDATE media SET local_path = '/storage/emulated/0/DCIM/VID_1.mp4' "
      'WHERE id = ?',
      [id],
    );

    final moved = await repo.relinkToGalleryAsset(
      id,
      assetId: '42',
      fromPath: _cachePath,
    );

    expect(moved, isFalse);
    final after = await row();
    expect(after['local_path'], '/storage/emulated/0/DCIM/VID_1.mp4');
    expect(after['source_type'], MediaSourceType.localFile.name);
  });

  test('matches a picker path kept only in file_path', () async {
    await db.customStatement(
      'UPDATE media SET local_path = NULL WHERE id = ?',
      [id],
    );

    final moved = await repo.relinkToGalleryAsset(
      id,
      assetId: '42',
      fromPath: _cachePath,
    );

    expect(moved, isTrue);
    expect((await row())['platform_asset_id'], '42');
  });

  test('relinkPickerRow moves the row from the path it was read at', () async {
    final item = (await repo.getMediaById(id))!;

    expect(await relinkPickerRow(repo, item, '42'), isTrue);
    expect((await row())['platform_asset_id'], '42');
  });

  test('relinkPickerRow reads a path kept only in file_path', () async {
    await db.customStatement(
      'UPDATE media SET local_path = NULL WHERE id = ?',
      [id],
    );
    final item = (await repo.getMediaById(id))!;

    expect(await relinkPickerRow(repo, item, '42'), isTrue);
    expect((await row())['platform_asset_id'], '42');
  });

  group('when the dive already links the asset', () {
    /// Puts the dead row on dive d1, and a gallery row for asset '42' on
    /// [otherDive]: the video re-added after #5400.
    Future<void> seed({required String otherDive}) async {
      await insertTestSite('s1', 'Blue Hole');
      await insertTestDive(id: 'd1', at: DateTime(2026, 12, 3), siteId: 's1');
      await insertTestDive(id: 'd2', at: DateTime(2026, 12, 4), siteId: 's1');
      await db.customStatement("UPDATE media SET dive_id = 'd1' WHERE id = ?", [
        id,
      ]);
      await repo.createMedia(
        MediaItem(
          id: '',
          diveId: otherDive,
          mediaType: MediaType.video,
          sourceType: MediaSourceType.platformGallery,
          platformAssetId: '42',
          originalFilename: 'VID_1.mp4',
          takenAt: DateTime(2026, 12, 3),
          createdAt: DateTime(2026, 12, 3),
          updatedAt: DateTime(2026, 12, 3),
        ),
      );
    }

    test('the dead row is left as it is, not doubled', () async {
      await seed(otherDive: 'd1');

      final moved = await repo.relinkToGalleryAsset(
        id,
        assetId: '42',
        fromPath: _cachePath,
      );

      expect(moved, isFalse);
      final after = await row();
      expect(after['source_type'], MediaSourceType.localFile.name);
      expect(after['local_path'], _cachePath);
    });

    test('a link made on another device counts too', () async {
      // That device stored its own id for the photo (#885); this device
      // resolves it to '42', so moving the dead row would show it twice.
      await seed(otherDive: 'd2');
      final asked = <String>[];
      final item = (await repo.getMediaById(id))!;

      final moved = await relinkPickerRow(
        repo,
        item,
        '42',
        linkedOnDive: (diveId) async {
          asked.add(diveId);
          return {'42'};
        },
      );

      expect(moved, isFalse);
      expect(asked, ['d1']);
      expect((await row())['source_type'], MediaSourceType.localFile.name);
    });

    test(
      'an unreadable list of the dive\'s links does not stop the move',
      () async {
        await seed(otherDive: 'd2');
        final item = (await repo.getMediaById(id))!;

        final moved = await relinkPickerRow(
          repo,
          item,
          '42',
          linkedOnDive: (_) async => throw StateError('resolver'),
        );

        expect(moved, isTrue);
      },
    );

    test('another dive\'s link of it does not count', () async {
      await seed(otherDive: 'd2');

      final moved = await repo.relinkToGalleryAsset(
        id,
        assetId: '42',
        fromPath: _cachePath,
      );

      expect(moved, isTrue);
    });
  });
}
