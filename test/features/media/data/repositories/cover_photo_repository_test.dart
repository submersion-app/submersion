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
import 'package:submersion/features/media/domain/cover_owner.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/trips/data/repositories/trip_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';

import '../../../../helpers/test_database.dart';

/// Cover photos for sites, dives and trips (issue #2023): which photos may
/// stand for a record, the writer, the batched list read and clearing.
void main() {
  late AppDatabase db;
  late CoverPhotoRepository covers;
  late MediaRepository media;

  late String siteId;
  late String otherSiteId;
  late String tripId;
  late String diveId;
  late String otherDiveId;

  setUp(() async {
    db = await setUpTestDatabase();
    covers = CoverPhotoRepository();
    media = MediaRepository();
    siteId = (await SiteRepository().createSite(
      const DiveSite(id: '', name: 'Salt Pier'),
    )).id;
    otherSiteId = (await SiteRepository().createSite(
      const DiveSite(id: '', name: 'Hilma Hooker'),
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
    otherDiveId = (await DiveRepository().createDive(
      Dive(id: '', dateTime: DateTime.utc(2027, 3, 8, 9)),
    )).id;
  });

  tearDown(tearDownTestDatabase);

  var counter = 0;
  Future<String> addMedia({
    String? diveId,
    String? siteId,
    String? tripId,
    MediaType type = MediaType.photo,
    DateTime? takenAt,
  }) async {
    final at = takenAt ?? DateTime.utc(2027, 3, 7, 9, 30);
    counter++;
    return (await media.createMedia(
      MediaItem(
        id: '',
        diveId: diveId,
        siteId: siteId,
        tripId: tripId,
        filePath: '/photos/cover-$counter.jpg',
        mediaType: type,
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

  Future<List<String>> pendingIds(String entityType) async => [
    for (final row
        in await db
            .customSelect(
              'SELECT record_id FROM sync_records '
              'WHERE entity_type = ?',
              variables: [Variable(entityType)],
            )
            .get())
      row.read<String>('record_id'),
  ];

  test('site cover may be an attached photo or a photo of a dive at the '
      'site', () async {
    final attached = await addMedia(siteId: siteId);
    final fromDive = await addMedia(diveId: diveId);
    final elsewhere = await addMedia(diveId: otherDiveId);
    expect(
      (await covers.coverFor(CoverOwner.site, siteId, attached))?.id,
      attached,
    );
    expect(
      (await covers.coverFor(CoverOwner.site, siteId, fromDive))?.id,
      fromDive,
    );
    expect(await covers.coverFor(CoverOwner.site, siteId, elsewhere), isNull);
    expect(await covers.coverFor(CoverOwner.site, siteId, null), isNull);
    expect(await covers.coverFor(CoverOwner.site, siteId, 'gone'), isNull);
  });

  test('dive cover must be the dive\'s own photo', () async {
    final own = await addMedia(diveId: diveId);
    final attachedToSite = await addMedia(siteId: siteId);
    expect((await covers.coverFor(CoverOwner.dive, diveId, own))?.id, own);
    expect(
      await covers.coverFor(CoverOwner.dive, diveId, attachedToSite),
      isNull,
    );
  });

  test('trip cover must be a photo of one of its dives', () async {
    final ofTripDive = await addMedia(diveId: diveId);
    final ofOtherDive = await addMedia(diveId: otherDiveId);
    expect(
      (await covers.coverFor(CoverOwner.trip, tripId, ofTripDive))?.id,
      ofTripDive,
    );
    expect(await covers.coverFor(CoverOwner.trip, tripId, ofOtherDive), isNull);
  });

  test('a photo or video on the trip itself may stand for the trip', () async {
    final onTrip = await addMedia(
      tripId: tripId,
      takenAt: DateTime.utc(2027, 3, 8),
    );
    final onTripVideo = await addMedia(tripId: tripId, type: MediaType.video);
    expect(
      (await covers.coverFor(CoverOwner.trip, tripId, onTrip))?.id,
      onTrip,
    );
    expect(
      (await covers.coverFor(CoverOwner.trip, tripId, onTripVideo))?.id,
      onTripVideo,
    );
    expect(
      [for (final m in await covers.candidates(CoverOwner.trip, tripId)) m.id],
      [onTrip, onTripVideo],
    );
    await covers.setCover(CoverOwner.trip, tripId, onTrip);
    expect(await covers.validCovers(CoverOwner.trip), {tripId: onTrip});
  });

  // The trip pages count a side trip's dives and photos as the larger
  // trip's (issue #3658), so its cover may be one of them.
  test('a photo on a side trip, or of its dive, may stand for the larger '
      'trip', () async {
    final at = DateTime.utc(2027, 3, 9);
    final sideTripId = (await TripRepository().createTrip(
      Trip(
        id: '',
        name: 'Klein Bonaire day',
        startDate: at,
        endDate: at,
        parentTripId: tripId,
        createdAt: at,
        updatedAt: at,
      ),
    )).id;
    final sideDiveId = (await DiveRepository().createDive(
      Dive(id: '', dateTime: DateTime.utc(2027, 3, 9, 9), tripId: sideTripId),
    )).id;
    final onSideTrip = await addMedia(tripId: sideTripId);
    final ofSideDive = await addMedia(diveId: sideDiveId);

    for (final photo in [onSideTrip, ofSideDive]) {
      expect(
        (await covers.coverFor(CoverOwner.trip, tripId, photo))?.id,
        photo,
      );
    }
    expect(
      {for (final m in await covers.candidates(CoverOwner.trip, tripId)) m.id},
      {onSideTrip, ofSideDive},
    );
    await covers.setCover(CoverOwner.trip, tripId, ofSideDive);
    expect(await covers.validCovers(CoverOwner.trip), {tripId: ofSideDive});
  });

  // Most dive media is video (issue #5767): a trip filmed on a GoPro had
  // almost nothing to choose from, and one with only videos no cover at
  // all. A video stands for a record through its poster frame.
  test('a video of the record may stand for it', () async {
    final video = await addMedia(diveId: diveId, type: MediaType.video);
    final siteVideo = await addMedia(siteId: siteId, type: MediaType.video);
    for (final (owner, ownerId, mediaId) in [
      (CoverOwner.dive, diveId, video),
      (CoverOwner.site, siteId, video),
      (CoverOwner.site, siteId, siteVideo),
      (CoverOwner.trip, tripId, video),
    ]) {
      expect(
        (await covers.coverFor(owner, ownerId, mediaId))?.id,
        mediaId,
        reason: '$owner',
      );
    }
    await covers.setCover(CoverOwner.trip, tripId, video);
    expect(await covers.validCovers(CoverOwner.trip), {tripId: video});
  });

  test('a document or signature never qualifies', () async {
    final doc = await addMedia(siteId: siteId, type: MediaType.document);
    final diveDoc = await addMedia(diveId: diveId, type: MediaType.document);
    final signature = await addMedia(
      diveId: diveId,
      type: MediaType.instructorSignature,
    );
    // A buddy signature and the legacy camelCase instructor spelling have
    // no MediaType of their own: written here as stored.
    final buddy = await addMedia(diveId: diveId);
    final legacySignature = await addMedia(diveId: diveId);
    for (final (id, type) in [
      (buddy, 'buddy_signature'),
      (legacySignature, 'instructorSignature'),
    ]) {
      await db.customStatement('UPDATE media SET file_type = ? WHERE id = ?', [
        type,
        id,
      ]);
    }
    expect(await covers.coverFor(CoverOwner.site, siteId, doc), isNull);
    for (final mediaId in [diveDoc, signature, buddy, legacySignature]) {
      expect(await covers.coverFor(CoverOwner.dive, diveId, mediaId), isNull);
      expect(await covers.coverFor(CoverOwner.trip, tripId, mediaId), isNull);
    }
    expect(await covers.candidates(CoverOwner.trip, tripId), isEmpty);
  });

  // parseMediaType reads any file_type it does not know as a photo, so a row
  // stored under an older spelling is a photo everywhere else in the app.
  test('a photo stored under a legacy file_type spelling qualifies', () async {
    final legacy = await addMedia(diveId: diveId);
    await db.customStatement(
      "UPDATE media SET file_type = 'image' WHERE id = ?",
      [legacy],
    );
    expect(
      (await covers.coverFor(CoverOwner.trip, tripId, legacy))?.id,
      legacy,
    );
  });

  test('setCover refuses a photo that fails the rule', () async {
    final elsewhere = await addMedia(diveId: otherDiveId);
    await expectLater(
      covers.setCover(CoverOwner.dive, diveId, elsewhere),
      throwsArgumentError,
    );
    expect(await rawCover('dives', diveId), isNull);
  });

  test(
    'setCover on a missing row throws StateError and marks nothing',
    () async {
      await expectLater(
        covers.setCover(CoverOwner.trip, 'no-such-trip', null),
        throwsStateError,
      );
      expect(await pendingIds('trips'), isNot(contains('no-such-trip')));
    },
  );

  test('setCover writes, clears and marks the record pending', () async {
    final photo = await addMedia(diveId: diveId);
    await covers.setCover(CoverOwner.site, siteId, photo);
    await covers.setCover(CoverOwner.dive, diveId, photo);
    await covers.setCover(CoverOwner.trip, tripId, photo);
    expect(await rawCover('dive_sites', siteId), photo);
    expect(await rawCover('dives', diveId), photo);
    expect(await rawCover('trips', tripId), photo);
    expect(await pendingIds('diveSites'), contains(siteId));
    expect(await pendingIds('dives'), contains(diveId));
    expect(await pendingIds('trips'), contains(tripId));

    await covers.setCover(CoverOwner.dive, diveId, null);
    expect(await rawCover('dives', diveId), isNull);
  });

  test('setCover on a library site does not mark it pending', () async {
    await db.customUpdate(
      "UPDATE dive_sites SET shared_library_id = 'lib-1' WHERE id = ?",
      variables: [Variable(siteId)],
    );
    await db.customStatement('DELETE FROM sync_records');
    final photo = await addMedia(siteId: siteId);
    await covers.setCover(CoverOwner.site, siteId, photo);
    expect(await rawCover('dive_sites', siteId), photo);
    expect(await pendingIds('diveSites'), isNot(contains(siteId)));
  });

  test('cover follows the dive\'s current site and trip', () async {
    final photo = await addMedia(diveId: diveId);
    await covers.setCover(CoverOwner.site, siteId, photo);
    await covers.setCover(CoverOwner.trip, tripId, photo);

    await db.customUpdate(
      'UPDATE dives SET site_id = ?, trip_id = NULL WHERE id = ?',
      variables: [Variable(otherSiteId), Variable(diveId)],
    );

    expect(await covers.coverFor(CoverOwner.site, siteId, photo), isNull);
    expect(await covers.coverFor(CoverOwner.trip, tripId, photo), isNull);
    expect(await covers.validCovers(CoverOwner.site), isNot(contains(siteId)));
    // Nothing is written on read: the ids stay, and come back with the dive.
    expect(await rawCover('dive_sites', siteId), photo);
    expect(await rawCover('trips', tripId), photo);
  });

  test('validCovers returns only covers that pass the rule', () async {
    final photo = await addMedia(diveId: diveId);
    await covers.setCover(CoverOwner.dive, diveId, photo);
    await covers.setCover(CoverOwner.site, siteId, photo);
    await db.customUpdate(
      "UPDATE dives SET cover_media_id = 'gone' WHERE id = ?",
      variables: [Variable(otherDiveId)],
    );
    expect(await covers.validCovers(CoverOwner.dive), {diveId: photo});
    expect(await covers.validCovers(CoverOwner.site), {siteId: photo});
    expect(await covers.validCovers(CoverOwner.trip), isEmpty);
  });

  test('clearCoversNaming clears every owner naming the photo', () async {
    final photo = await addMedia(diveId: diveId);
    final kept = await addMedia(diveId: diveId);
    await covers.setCover(CoverOwner.site, siteId, photo);
    await covers.setCover(CoverOwner.dive, diveId, photo);
    await covers.setCover(CoverOwner.trip, tripId, kept);

    await db.customUpdate(
      'DELETE FROM media WHERE id = ?',
      variables: [Variable(photo)],
    );
    await covers.clearCoversNaming([photo]);

    expect(await rawCover('dive_sites', siteId), isNull);
    expect(await rawCover('dives', diveId), isNull);
    expect(await rawCover('trips', tripId), kept);
  });

  test(
    'clearCoversNaming keeps a cover its photo still qualifies for',
    () async {
      // Attached to the site and to a dive at it: leaving the dive, the photo
      // stops standing for the dive and the trip but still stands for the site.
      final photo = await addMedia(diveId: diveId, siteId: siteId);
      await covers.setCover(CoverOwner.site, siteId, photo);
      await covers.setCover(CoverOwner.dive, diveId, photo);
      await covers.setCover(CoverOwner.trip, tripId, photo);
      // Off the dive (issue #5272: a dive is a link).
      await db.customUpdate(
        'DELETE FROM media_owner_links WHERE media_id = ? '
        'AND dive_id IS NOT NULL',
        variables: [Variable(photo)],
      );

      await covers.clearCoversNaming([photo]);

      expect(await rawCover('dive_sites', siteId), photo);
      expect(await rawCover('dives', diveId), isNull);
      expect(await rawCover('trips', tripId), isNull);
    },
  );

  test('candidates lists qualifying photos and videos newest first', () async {
    final older = await addMedia(
      siteId: siteId,
      takenAt: DateTime.utc(2027, 3, 6),
    );
    final newer = await addMedia(
      diveId: diveId,
      takenAt: DateTime.utc(2027, 3, 9),
    );
    final video = await addMedia(diveId: diveId, type: MediaType.video);
    await addMedia(diveId: diveId, type: MediaType.document);
    await addMedia(diveId: otherDiveId);
    expect(
      [for (final m in await covers.candidates(CoverOwner.site, siteId)) m.id],
      [newer, video, older],
    );
    expect(
      [for (final m in await covers.candidates(CoverOwner.trip, tripId)) m.id],
      [newer, video],
    );
  });
}
