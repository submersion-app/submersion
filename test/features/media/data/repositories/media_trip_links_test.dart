import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/repositories/media_trip_links.dart';
import 'package:submersion/features/media/data/services/media_unlink_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/core/database/owner_link_identity.dart';
import 'package:submersion/features/media/data/repositories/media_owner_link_repository.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';

import '../../../../helpers/test_database.dart';

/// Writes to a photo's home on a trip (issue #1746): the Scan's move to a
/// dive, and the viewer's Unlink from the trip.
void main() {
  late AppDatabase db;
  late MediaRepository media;

  setUp(() async {
    db = await setUpTestDatabase();
    media = MediaRepository();
    await db.customStatement(
      'INSERT INTO trips (id, name, start_date, end_date, created_at, '
      "updated_at) VALUES ('T', 'T', 0, 1, 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO dives (id, dive_date_time, trip_id, created_at, '
      "updated_at) VALUES ('d1', 0, 'T', 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO dive_sites (id, name, created_at, updated_at) '
      "VALUES ('s1', 's1', 0, 0)",
    );
  });
  tearDown(tearDownTestDatabase);

  Future<String> tripPhoto({String? siteId}) async => (await media.createMedia(
    MediaItem(
      id: '',
      tripId: 'T',
      siteId: siteId,
      filePath: '/p.jpg',
      mediaType: MediaType.photo,
      takenAt: DateTime.utc(2026, 4, 12),
      createdAt: DateTime.utc(2026, 4, 12),
      updatedAt: DateTime.utc(2026, 4, 12),
    ),
  )).id;

  Future<bool> isPending(String id) async =>
      (await SyncRepository().getPendingRecords()).any(
        (r) => r.entityType == 'media' && r.recordId == id,
      );

  test(
    'moveTripMediaToDive sets the dive, clears the trip, marks pending',
    () async {
      final id = await tripPhoto();
      await SyncRepository().clearPendingRecords();

      await moveTripMediaToDive(db, SyncRepository(), {id: 'd1'});

      final row = (await media.getMediaById(id))!;
      expect(row.diveId, 'd1');
      expect(row.tripId, isNull);
      // The move travels as its link records (issue #5272).
      final pending = await SyncRepository().getPendingRecords();
      expect(
        pending.map((r) => r.recordId),
        contains(mediaOwnerLinkId(id, 'dive', 'd1')),
      );
    },
  );

  test('a row whose trip was cleared meanwhile is left alone', () async {
    final id = await tripPhoto();
    await MediaOwnerLinkRepository().unlink(
      id,
      const MediaOwnerRef(MediaOwnerKind.trip, 'T'),
    );
    await SyncRepository().clearPendingRecords();

    await moveTripMediaToDive(db, SyncRepository(), {id: 'd1'});

    expect((await media.getMediaById(id))!.diveId, isNull);
    expect(await isPending(id), isFalse);
  });

  test('a kept photo on a trip is not one kept with no place', () async {
    await media.createMedia(
      MediaItem(
        id: 'kept-on-trip',
        tripId: 'T',
        retainInLibrary: true,
        filePath: '/k.jpg',
        localPath: '/k.jpg',
        mediaType: MediaType.photo,
        takenAt: DateTime.utc(2026, 4, 12),
        createdAt: DateTime.utc(2026, 4, 12),
        updatedAt: DateTime.utc(2026, 4, 12),
      ),
    );

    expect(
      await media.getLinkedLocalPathsUnplaced(),
      isNot(contains('/k.jpg')),
    );
  });

  group('MediaUnlinkService.unlinkFromTrip', () {
    late List<String> deleted;
    late MediaUnlinkService service;

    setUp(() {
      deleted = [];
      service = MediaUnlinkService(
        repository: media,
        deleteMedia: (ids) async => deleted.addAll(ids),
      );
    });

    test('a trip-only photo is deleted', () async {
      final id = await tripPhoto();
      await service.unlinkFromTrip([id], tripId: 'T');
      expect(deleted, [id]);
    });

    test('a trip photo the diver kept stays, off the trip', () async {
      await media.createMedia(
        MediaItem(
          id: 'kept',
          tripId: 'T',
          retainInLibrary: true,
          filePath: '/k.jpg',
          mediaType: MediaType.photo,
          takenAt: DateTime.utc(2026, 4, 12),
          createdAt: DateTime.utc(2026, 4, 12),
          updatedAt: DateTime.utc(2026, 4, 12),
        ),
      );
      await service.unlinkFromTrip(['kept'], tripId: 'T');
      expect(deleted, isEmpty);
      expect((await media.getMediaById('kept'))!.tripId, isNull);
    });

    test('unlinkFromTripPhotos takes a dive photo off its dive and a trip '
        'photo off the trip', () async {
      final onTrip = await tripPhoto();
      final onDive = (await media.createMedia(
        MediaItem(
          id: '',
          diveId: 'd1',
          filePath: '/d.jpg',
          mediaType: MediaType.photo,
          takenAt: DateTime.utc(2026, 4, 12),
          createdAt: DateTime.utc(2026, 4, 12),
          updatedAt: DateTime.utc(2026, 4, 12),
        ),
      )).id;

      await service.unlinkFromTripPhotos([onTrip, onDive], tripId: 'T');

      expect(deleted, unorderedEquals([onTrip, onDive]));
    });

    test('only trip photos the unlink deletes are at risk', () async {
      final kept = await tripPhoto(siteId: 's1');
      final goes = await tripPhoto();
      for (final id in [kept, goes]) {
        await media.updateMedia(
          (await media.getMediaById(id))!.copyWith(caption: 'Dinner'),
        );
      }

      expect(
        await service.idsWithUserMetadataAtRiskForTripPhotos([
          kept,
          goes,
        ], tripId: 'T'),
        {goes},
      );
    });

    test('a photo with a site keeps its row with the trip cleared', () async {
      final id = await tripPhoto(siteId: 's1');
      await service.unlinkFromTrip([id], tripId: 'T');
      expect(deleted, isEmpty);
      final row = (await media.getMediaById(id))!;
      expect(row.tripId, isNull);
      expect(row.siteId, 's1');
    });
  });
}
