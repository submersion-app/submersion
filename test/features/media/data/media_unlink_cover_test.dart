import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart'
    hide Dive, DiveSite, Trip;
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/media/data/repositories/cover_photo_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/media_unlink_service.dart';
import 'package:submersion/features/media/domain/cover_owner.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/trips/data/repositories/trip_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';

import '../../../helpers/test_database.dart';

/// A cover clears when its photo leaves the record it stands for (issue
/// #2023), on every unlink path, and only then.
void main() {
  late AppDatabase db;
  late MediaRepository media;
  late CoverPhotoRepository covers;
  late MediaUnlinkService service;
  late String siteId;
  late String tripId;
  late String diveId;

  setUp(() async {
    db = await setUpTestDatabase();
    media = MediaRepository();
    covers = CoverPhotoRepository();
    service = MediaUnlinkService(
      repository: media,
      deleteMedia: (ids) => MediaRepository().deleteMultipleMedia(ids),
      covers: covers,
    );
    siteId = (await SiteRepository().createSite(
      const DiveSite(id: '', name: 'Salt Pier'),
    )).id;
    final at = DateTime.utc(2027, 3, 6);
    tripId = (await TripRepository().createTrip(
      Trip(
        id: '',
        name: 'Bonaire 2027',
        startDate: at,
        endDate: at.add(const Duration(days: 6)),
        createdAt: at,
        updatedAt: at,
      ),
    )).id;
    diveId = (await DiveRepository().createDive(
      Dive(
        id: '',
        dateTime: DateTime.utc(2027, 3, 7, 9),
        site: DiveSite(id: siteId, name: 'Salt Pier'),
        tripId: tripId,
      ),
    )).id;
  });

  tearDown(tearDownTestDatabase);

  var counter = 0;
  Future<String> addPhoto({
    String? diveId,
    String? siteId,
    String? tripId,
  }) async {
    final at = DateTime.utc(2027, 3, 7, 9, 30);
    counter++;
    return (await media.createMedia(
      MediaItem(
        id: '',
        diveId: diveId,
        siteId: siteId,
        tripId: tripId,
        filePath: '/photos/unlink-cover-$counter.jpg',
        mediaType: MediaType.photo,
        takenAt: at,
        createdAt: at,
        updatedAt: at,
      ),
    )).id;
  }

  Future<Object?> rawCover(String table, String id) async =>
      (await db
              .customSelect(
                'SELECT cover_media_id FROM $table WHERE id = ?',
                variables: [Variable(id)],
              )
              .getSingle())
          .data['cover_media_id'];

  test(
    'unlinking a dive\'s cover photo clears the dive and trip covers',
    () async {
      final photo = await addPhoto(diveId: diveId);
      await covers.setCover(CoverOwner.dive, diveId, photo);
      await covers.setCover(CoverOwner.trip, tripId, photo);
      await covers.setCover(CoverOwner.site, siteId, photo);

      await service.unlinkFromDive([photo], diveId: diveId);

      expect(await rawCover('dives', diveId), isNull);
      expect(await rawCover('trips', tripId), isNull);
      expect(await rawCover('dive_sites', siteId), isNull);
    },
  );

  test(
    'unlinking from the dive keeps the site cover the site still holds',
    () async {
      final photo = await addPhoto(diveId: diveId, siteId: siteId);
      await covers.setCover(CoverOwner.dive, diveId, photo);
      await covers.setCover(CoverOwner.site, siteId, photo);

      await service.unlinkFromDive([photo], diveId: diveId);

      expect(await rawCover('dives', diveId), isNull);
      expect(await rawCover('dive_sites', siteId), photo);
    },
  );

  test(
    'unlinking a site attachment that is the site cover clears it',
    () async {
      final photo = await addPhoto(siteId: siteId);
      await covers.setCover(CoverOwner.site, siteId, photo);

      await service.unlinkFromSite([photo], siteId: siteId);

      expect(await rawCover('dive_sites', siteId), isNull);
    },
  );

  test(
    'unlinking a photo on the trip itself that is the trip cover clears it',
    () async {
      final photo = await addPhoto(tripId: tripId);
      await covers.setCover(CoverOwner.trip, tripId, photo);

      await service.unlinkFromTripPhotos([photo], tripId: tripId);

      expect(await rawCover('trips', tripId), isNull);
    },
  );

  test('library unlink clears every cover naming the photo', () async {
    final photo = await addPhoto(diveId: diveId);
    await covers.setCover(CoverOwner.dive, diveId, photo);
    await covers.setCover(CoverOwner.trip, tripId, photo);
    await covers.setCover(CoverOwner.site, siteId, photo);

    await service.unlinkFromLibrary([photo]);

    expect(await rawCover('dives', diveId), isNull);
    expect(await rawCover('trips', tripId), isNull);
    expect(await rawCover('dive_sites', siteId), isNull);
  });

  test('unlinking another photo leaves the cover', () async {
    final cover = await addPhoto(diveId: diveId);
    final other = await addPhoto(diveId: diveId);
    await covers.setCover(CoverOwner.dive, diveId, cover);

    await service.unlinkFromDive([other], diveId: diveId);
    await service.unlinkEverywhere([other]);

    expect(await rawCover('dives', diveId), cover);
  });
}
