import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' hide Dive;
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/media/data/repositories/media_owner_link_repository.dart';
import 'package:submersion/features/media/data/services/existing_media_matcher.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';

import '../../../../helpers/test_database.dart';
import '../repositories/species_photo_fixtures.dart';

/// An import of a photo the diver already has finds that photo, so it is
/// linked rather than copied (issue #5272).
void main() {
  late AppDatabase db;
  late ExistingMediaMatcher matcher;

  Future<void> asset(
    String id, {
    String? platformAssetId,
    String? localPath,
    String? cloudAssetId,
    int createdAt = 0,
    String fileType = 'photo',
    String? observationId,
  }) async {
    await insertTestMedia(id: id, fileType: fileType);
    await db.customStatement(
      'UPDATE media SET platform_asset_id = ?, local_path = ?, '
      'cloud_asset_id = ?, created_at = ?, observation_id = ? WHERE id = ?',
      [platformAssetId, localPath, cloudAssetId, createdAt, observationId, id],
    );
  }

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    matcher = ExistingMediaMatcher(db);
    await insertTestDiver('me');
    await insertTestDiver('them');
    await insertTestDive(id: 'd1', at: DateTime(2024, 1, 10), diverId: 'me');
    await insertTestDive(id: 'd2', at: DateTime(2024, 1, 11), diverId: 'me');
    await insertTestDive(
      id: 'theirs',
      at: DateTime(2024, 1, 10),
      diverId: 'them',
    );
  });

  tearDown(tearDownTestDatabase);

  Future<void> on(String mediaId, String diveId) => MediaOwnerLinkRepository()
      .link(mediaId, MediaOwnerRef(MediaOwnerKind.dive, diveId));

  test('matcher returns the oldest of two copies', () async {
    await asset('newer', platformAssetId: 'IMG_1', createdAt: 20);
    await asset('older', platformAssetId: 'IMG_1', createdAt: 10);
    await on('newer', 'd1');
    await on('older', 'd1');

    final found = await matcher.match(platformAssetId: 'IMG_1', diverId: 'me');

    expect(found, 'older');
  });

  test('a desktop file matches on its path', () async {
    await asset('p', localPath: '/photos/a.jpg');
    await on('p', 'd1');

    expect(await matcher.match(localPath: '/photos/a.jpg', diverId: 'me'), 'p');
    expect(
      await matcher.match(localPath: '/photos/b.jpg', diverId: 'me'),
      isNull,
    );
  });

  test('a photo on another diver\'s record only is not matched', () async {
    await asset('p', platformAssetId: 'IMG_1');
    await on('p', 'theirs');

    expect(
      await matcher.match(platformAssetId: 'IMG_1', diverId: 'me'),
      isNull,
    );
  });

  test('signatures and check-in photos never match', () async {
    await asset(
      'sig',
      platformAssetId: 'IMG_1',
      fileType: 'instructor_signature',
    );
    await asset('checkin', platformAssetId: 'IMG_1', observationId: 'o1');
    await on('sig', 'd1');
    await on('checkin', 'd1');

    expect(
      await matcher.match(platformAssetId: 'IMG_1', diverId: 'me'),
      isNull,
    );
  });

  test('a site with no diver is every diver\'s: its photo matches, and an '
      'import onto it links', () async {
    await insertTestSite('shared', 'Blue Hole');
    await asset('p', platformAssetId: 'IMG_1');
    await MediaOwnerLinkRepository().link(
      'p',
      const MediaOwnerRef(MediaOwnerKind.site, 'shared'),
    );

    expect(await matcher.match(platformAssetId: 'IMG_1', diverId: 'me'), 'p');
    expect(await matcher.match(platformAssetId: 'IMG_1', diverId: null), 'p');
  });

  test('no identity, no match', () async {
    await asset('p');
    await on('p', 'd1');

    expect(await matcher.match(diverId: 'me'), isNull);
  });

  group('linking', () {
    MediaItem onto(String diveId, {String? platformAssetId}) => MediaItem(
      id: '',
      diveId: diveId,
      platformAssetId: platformAssetId,
      mediaType: MediaType.photo,
      takenAt: DateTime.utc(2024, 1, 10),
      createdAt: DateTime.utc(2024, 1, 10),
      updatedAt: DateTime.utc(2024, 1, 10),
    );

    test('a gallery photo already on one dive, imported onto another, '
        'is the same row on both', () async {
      await asset('p', platformAssetId: 'IMG_1');
      await on('p', 'd1');

      final id = await ExistingMediaLinker(
        db,
      ).linkExisting(onto('d2', platformAssetId: 'IMG_1'));

      expect(id, 'p');
      final owners = await MediaOwnerLinkRepository().ownersOf('p');
      expect(owners.idsOf(MediaOwnerKind.dive).toSet(), {'d1', 'd2'});
    });

    test('a connector photo a scan attached while a sitting held it is '
        'the same row at the sitting\'s Save', () async {
      await insertTestMedia(id: 'scanned');
      await db.customStatement(
        "UPDATE media SET source_type = 'serviceConnector', "
        "connector_account_id = 'immich1', remote_asset_id = 'a1' "
        "WHERE id = 'scanned'",
      );
      await on('scanned', 'd1');
      final held = onto(
        'd1',
      ).copyWith(connectorAccountId: 'immich1', remoteAssetId: 'a1');

      expect(await ExistingMediaLinker(db).linkExisting(held), 'scanned');
      final owners = await MediaOwnerLinkRepository().ownersOf('scanned');
      expect(owners.idsOf(MediaOwnerKind.dive), ['d1']);
      // The same asset id under another account is another asset.
      expect(
        await matcher.match(
          connectorAccountId: 'lr1',
          remoteAssetId: 'a1',
          diverId: 'me',
        ),
        isNull,
      );
    });

    test('nothing to match: no link, the caller creates the row', () async {
      expect(
        await ExistingMediaLinker(
          db,
        ).linkExisting(onto('d2', platformAssetId: 'IMG_9')),
        isNull,
      );
    });
  });
}
