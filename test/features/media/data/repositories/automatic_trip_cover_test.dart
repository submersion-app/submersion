import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/media/data/repositories/cover_photo_repository.dart';
import 'package:submersion/features/media/domain/cover_owner.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';

import '../../../../helpers/test_database.dart';

/// The photo a trip shows until its diver chooses a cover (issue #6062):
/// worked out from the trip's own photos when asked, never stored.
void main() {
  late AppDatabase db;
  late CoverPhotoRepository covers;

  Future<void> trip(
    String id, {
    String? parentId,
    String? diverId,
    bool shared = false,
  }) => db
      .into(db.trips)
      .insert(
        TripsCompanion.insert(
          id: id,
          name: id,
          diverId: Value(diverId),
          isShared: Value(shared),
          parentTripId: Value(parentId),
          createdAt: 0,
          updatedAt: 7,
        ),
      );

  Future<void> dive(String id, {String? tripId, String? diverId}) => db
      .into(db.dives)
      .insert(
        DivesCompanion(
          id: Value(id),
          diverId: Value(diverId),
          tripId: Value(tripId),
          diveDateTime: const Value(0),
          createdAt: const Value(0),
          updatedAt: const Value(0),
        ),
      );

  Future<void> media(
    String id, {
    String? diveId,
    String? tripId,
    String type = 'photo',
    MediaSourceType source = MediaSourceType.platformGallery,
    bool favorite = false,
    bool orphaned = false,
    int? uploadedAt,
    int? compressedAt,
    int? thumbAt,
    int takenAt = 5000,
  }) => db
      .into(db.media)
      .insert(
        MediaCompanion.insert(
          id: id,
          legacyDiveId: Value(diveId),
          legacyTripId: Value(tripId),
          filePath: '/$id.jpg',
          fileType: Value(type),
          sourceType: Value(source.name),
          isFavorite: Value(favorite),
          isOrphaned: Value(orphaned),
          contentHash: Value(
            (uploadedAt ?? compressedAt ?? thumbAt) == null ? null : 'h-$id',
          ),
          remoteUploadedAt: Value(uploadedAt),
          remoteCompressedUploadedAt: Value(compressedAt),
          remoteThumbUploadedAt: Value(thumbAt),
          takenAt: Value(takenAt),
          createdAt: 0,
          updatedAt: 0,
        ),
      );

  Future<void> tag(String mediaId, {int? unconfirmed}) => db
      .into(db.mediaSpecies)
      .insert(
        MediaSpeciesCompanion.insert(
          id: 'tag-$mediaId',
          mediaId: mediaId,
          speciesId: 'sp',
          createdAt: 0,
          unconfirmed: Value(unconfirmed),
        ),
      );

  Future<List<String>> automatic(String tripId, {String? viewerId}) async => [
    for (final m in await covers.automaticTripCovers(
      tripId,
      viewerId: viewerId,
    ))
      m.id,
  ];

  setUp(() async {
    db = await setUpTestDatabase();
    covers = CoverPhotoRepository();
    await db
        .into(db.species)
        .insert(
          SpeciesCompanion.insert(
            id: 'sp',
            commonName: 'Turtle',
            category: 'reptile',
          ),
        );
    await trip('t1');
    await dive('d1', tripId: 't1');
    await dive('d2', tripId: 't1');
  });

  tearDown(tearDownTestDatabase);

  test(
    'a favourite dive photo leads, then a tagged one, then the earliest',
    () async {
      await media('late', diveId: 'd1', takenAt: 3000);
      await media('early', diveId: 'd1', takenAt: 1000);
      await media('tagged', diveId: 'd2', takenAt: 4000);
      await tag('tagged');
      expect(await automatic('t1'), ['tagged', 'early', 'late']);

      await media('fav', diveId: 'd2', favorite: true, takenAt: 9000);
      expect(await automatic('t1'), ['fav', 'tagged', 'early']);
    },
  );

  test('photos on the trip itself and on a side trip count', () async {
    await trip('side', parentId: 't1');
    await dive('sd', tripId: 'side');
    await media('onTrip', tripId: 't1', takenAt: 1000);
    await media('onSide', tripId: 'side', takenAt: 2000);
    await media('ofSideDive', diveId: 'sd', takenAt: 3000);

    expect(await automatic('t1'), ['onTrip', 'onSide', 'ofSideDive']);
    expect(await automatic('side'), ['onSide', 'ofSideDive']);
  });

  test('an unconfirmed species tag does not lift a photo', () async {
    await media('pending', diveId: 'd1', takenAt: 2000);
    await tag('pending', unconfirmed: 1);
    await media('plain', diveId: 'd1', takenAt: 1000);
    expect(await automatic('t1'), ['plain', 'pending']);
  });

  test('documents, signatures and missing photos are left out', () async {
    await media('doc', diveId: 'd1', type: 'document');
    await media('sig', diveId: 'd1', type: 'instructor_signature');
    await media('lost', diveId: 'd1', favorite: true, orphaned: true);
    await media('clip', diveId: 'd1', type: 'video');
    expect(await automatic('t1'), ['clip']);
  });

  // Drawing a photo from the cloud flags its missing original. Left out for
  // that, the photo on show would give way to the next, and that one to the
  // next, through the whole trip.
  test('a photo whose original is gone stays while the media store holds '
      'it', () async {
    await media('original', diveId: 'd1', orphaned: true, uploadedAt: 1);
    await media('smaller', diveId: 'd1', orphaned: true, compressedAt: 1);
    await media(
      'poster',
      diveId: 'd1',
      type: 'video',
      orphaned: true,
      thumbAt: 1,
    );
    await media('nowhere', diveId: 'd1', orphaned: true, favorite: true);
    expect(await automatic('t1'), ['original', 'smaller', 'poster']);
  });

  // The header asks for a photo's original and a video's poster. A copy it
  // cannot draw would use up one of its three tries.
  test('a photo or video whose original is gone is left out when the media '
      'store holds only a copy the header cannot draw', () async {
    await media(
      'thumbOnly',
      diveId: 'd1',
      source: MediaSourceType.localFile,
      orphaned: true,
      favorite: true,
      thumbAt: 1,
    );
    await media(
      'noPoster',
      diveId: 'd1',
      type: 'video',
      orphaned: true,
      favorite: true,
      uploadedAt: 1,
      compressedAt: 1,
    );
    await media('here', diveId: 'd1');
    expect(await automatic('t1'), ['here']);
  });

  // A connected service's row only ever stores a thumbnail, which the photo
  // view draws in place of the original.
  test('a connected service\'s photo stays with only its thumbnail '
      'stored', () async {
    await media(
      'service',
      diveId: 'd1',
      source: MediaSourceType.serviceConnector,
      orphaned: true,
      thumbAt: 1,
    );
    expect(await automatic('t1'), ['service']);
  });

  // Kept as a thumbnail alone (issue #5815), it is drawn from that once the
  // photo library no longer has it.
  test('a photo library photo stays with only its thumbnail stored', () async {
    await media('library', diveId: 'd1', orphaned: true, thumbAt: 1);
    expect(await automatic('t1'), ['library']);
  });

  test("another trip's photos are not picked", () async {
    await trip('t2');
    await dive('other', tripId: 't2');
    await media('elsewhere', diveId: 'other', favorite: true);
    expect(await automatic('t1'), isEmpty);
  });

  test('a photo on two dives of the trip is listed once', () async {
    await media('shared', diveId: 'd1', takenAt: 1000);
    await db
        .into(db.mediaOwnerLinks)
        .insert(
          MediaOwnerLinksCompanion.insert(
            id: 'second-link',
            mediaId: 'shared',
            diveId: const Value('d2'),
            createdAt: 0,
          ),
        );
    await media('next', diveId: 'd1', takenAt: 2000);
    expect(await automatic('t1'), ['shared', 'next']);
  });

  test('at most three are returned, however many qualify', () async {
    for (var i = 0; i < 10; i++) {
      await media('m$i', diveId: 'd1', takenAt: 1000 + i);
    }
    expect(await automatic('t1'), ['m0', 'm1', 'm2']);
  });

  test("another profile's dive photo is not picked for this viewer", () async {
    for (final id in ['ann', 'ben']) {
      await db
          .into(db.divers)
          .insert(
            DiversCompanion.insert(
              id: id,
              name: id,
              createdAt: 0,
              updatedAt: 0,
            ),
          );
    }
    await trip('both', diverId: 'ann', shared: true);
    await dive('da', tripId: 'both', diverId: 'ann');
    await dive('db', tripId: 'both', diverId: 'ben');
    await media('annPhoto', diveId: 'da', takenAt: 2000);
    await media('benPhoto', diveId: 'db', favorite: true, takenAt: 1000);

    expect(await automatic('both', viewerId: 'ann'), ['annPhoto']);
    expect(await automatic('both', viewerId: 'ben'), ['benPhoto']);
  });

  test('reading a pick writes nothing', () async {
    await media('p1', diveId: 'd1');
    Future<(Object?, int, String?, int)> state() async {
      final row = await (db.select(
        db.trips,
      )..where((t) => t.id.equals('t1'))).getSingle();
      final pending = await db.select(db.syncRecords).get();
      return (row.coverMediaId, row.updatedAt, row.hlc, pending.length);
    }

    final before = await state();
    expect(await automatic('t1'), ['p1']);
    expect((await covers.tripCovers('t1')).single.id, 'p1');
    expect(await state(), before);
  });

  group('tripCovers', () {
    setUp(() async {
      await media('fav', diveId: 'd1', favorite: true);
      await media('chosen', diveId: 'd2');
      await covers.setCover(CoverOwner.trip, 't1', 'chosen');
    });

    test('gives the chosen cover alone', () async {
      expect([for (final m in await covers.tripCovers('t1')) m.id], ['chosen']);
    });

    test('gives the automatic ones when the chosen photo left the '
        'trip', () async {
      await (db.update(db.dives)..where((d) => d.id.equals('d2'))).write(
        const DivesCompanion(tripId: Value(null)),
      );
      expect([for (final m in await covers.tripCovers('t1')) m.id], ['fav']);
    });
  });
}
