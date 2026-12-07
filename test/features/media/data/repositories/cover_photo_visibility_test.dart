import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/media/data/repositories/cover_photo_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/domain/cover_owner.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/trips/data/repositories/trip_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';

import '../../../../helpers/test_database.dart';

/// A cover as one profile sees it (issue #2023): the chooser offers, and the
/// pages and lists show, only photos the trip and site pages show that
/// profile. A shared trip shows each profile its own dives, and a photo on
/// another profile's private trip stays out of a shared site's attachments.
void main() {
  late CoverPhotoRepository covers;
  late String siteId;
  late String sharedTripId;
  late String annPhoto;
  late String benPhoto;
  late String benPrivatePhoto;

  final at = DateTime.utc(2027, 3, 7);

  Future<String> addMedia({String? diveId, String? siteId, String? tripId}) =>
      MediaRepository()
          .createMedia(
            MediaItem(
              id: '',
              diveId: diveId,
              siteId: siteId,
              tripId: tripId,
              filePath: '/photos/${diveId ?? tripId}.jpg',
              mediaType: MediaType.photo,
              takenAt: at,
              createdAt: at,
              updatedAt: at,
            ),
          )
          .then((m) => m.id);

  Future<String> addTrip(String diverId, {required bool shared}) =>
      TripRepository()
          .createTrip(
            Trip(
              id: '',
              name: 'Bonaire',
              startDate: at,
              endDate: at.add(const Duration(days: 6)),
              diverId: diverId,
              isShared: shared,
              createdAt: at,
              updatedAt: at,
            ),
          )
          .then((t) => t.id);

  Future<String> addDive(String diverId, String tripId) => DiveRepository()
      .createDive(Dive(id: '', dateTime: at, diverId: diverId, tripId: tripId))
      .then((d) => d.id);

  setUp(() async {
    await setUpTestDatabase();
    covers = CoverPhotoRepository();
    for (final id in ['ann', 'ben']) {
      await DiverRepository().createDiver(
        Diver(id: id, name: id, createdAt: at, updatedAt: at),
      );
    }
    siteId = (await SiteRepository().createSite(
      const DiveSite(id: '', name: 'Salt Pier', isShared: true),
    )).id;
    sharedTripId = await addTrip('ann', shared: true);
    annPhoto = await addMedia(diveId: await addDive('ann', sharedTripId));
    benPhoto = await addMedia(diveId: await addDive('ben', sharedTripId));
    benPrivatePhoto = await addMedia(
      siteId: siteId,
      tripId: await addTrip('ben', shared: false),
    );
  });

  tearDown(tearDownTestDatabase);

  Future<Set<String>> candidates(
    CoverOwner owner,
    String ownerId,
    String? viewerId,
  ) async => {
    for (final m in await covers.candidates(owner, ownerId, viewerId: viewerId))
      m.id,
  };

  test(
    'a shared trip offers each profile only its own dives\' photos',
    () async {
      expect(await candidates(CoverOwner.trip, sharedTripId, 'ann'), {
        annPhoto,
      });
      expect(await candidates(CoverOwner.trip, sharedTripId, 'ben'), {
        benPhoto,
      });
      expect(await candidates(CoverOwner.trip, sharedTripId, null), {
        annPhoto,
        benPhoto,
      });
    },
  );

  test('another profile\'s dive photo on a shared trip is no cover to a '
      'profile that cannot see that dive', () async {
    await covers.setCover(CoverOwner.trip, sharedTripId, benPhoto);

    expect(
      await covers.coverFor(
        CoverOwner.trip,
        sharedTripId,
        benPhoto,
        viewerId: 'ann',
      ),
      isNull,
    );
    expect(
      (await covers.coverFor(
        CoverOwner.trip,
        sharedTripId,
        benPhoto,
        viewerId: 'ben',
      ))?.id,
      benPhoto,
    );
    expect(await covers.validCovers(CoverOwner.trip, viewerId: 'ann'), {});
    expect(await covers.validCovers(CoverOwner.trip, viewerId: 'ben'), {
      sharedTripId: benPhoto,
    });
  });

  test('a site attachment on another profile\'s private trip stays out of '
      'that site\'s covers', () async {
    expect(await candidates(CoverOwner.site, siteId, 'ann'), isEmpty);
    expect(await candidates(CoverOwner.site, siteId, 'ben'), {benPrivatePhoto});

    await covers.setCover(CoverOwner.site, siteId, benPrivatePhoto);
    expect(await covers.validCovers(CoverOwner.site, viewerId: 'ann'), {});
  });
}
