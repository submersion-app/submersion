import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart'
    hide Dive, DiveSite, Trip;
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/data/services/dive_edit_save_service.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_header_fields.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/data/services/site_edit_save_service.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/editing/site_plain_fields.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/trips/data/repositories/itinerary_day_repository.dart';
import 'package:submersion/features/trips/data/repositories/liveaboard_details_repository.dart';
import 'package:submersion/features/trips/data/repositories/trip_repository.dart';
import 'package:submersion/features/trips/data/services/trip_edit_save_service.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';
import 'package:submersion/features/trips/presentation/editing/trip_edit_fields.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

import '../../../helpers/test_database.dart';

/// The cover is a field of the page's sitting, written on Save through the
/// cover writer (issue #2023).
void main() {
  late AppDatabase db;
  late SiteRepository sites;
  late DiveRepository dives;
  late TripRepository trips;
  late String siteId;
  late String tripId;
  late String diveId;

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    sites = SiteRepository();
    dives = DiveRepository();
    trips = TripRepository();
    siteId = (await sites.createSite(
      const DiveSite(id: '', name: 'Salt Pier'),
    )).id;
    final at = DateTime.utc(2027, 3, 6);
    tripId = (await trips.createTrip(
      Trip(
        id: '',
        name: 'Bonaire 2027',
        startDate: at,
        endDate: at.add(const Duration(days: 6)),
        createdAt: at,
        updatedAt: at,
      ),
    )).id;
    diveId = (await dives.createDive(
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
  Future<String> addPhoto({String? diveId, String? siteId}) async {
    final at = DateTime.utc(2027, 3, 7, 9, 30);
    counter++;
    return (await MediaRepository().createMedia(
      MediaItem(
        id: '',
        diveId: diveId,
        siteId: siteId,
        filePath: '/photos/sitting-cover-$counter.jpg',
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

  Future<void> saveTrip(EditSession<Trip> session) =>
      TripEditSaveService(
        trips,
        ItineraryDayRepository(),
        LiveaboardDetailsRepository(),
      ).save(
        tripId: tripId,
        apply: session.applyTo,
        changedCardIds: session.changedCardIds,
        actingDiverId: null,
      );

  Future<void> saveDive(EditSession<Dive> session) =>
      DiveEditSaveService(dives, trips).save(
        diveId: diveId,
        apply: session.applyTo,
        changedCardIds: session.changedCardIds,
      );

  Future<void> saveSite(
    EditSession<DiveSite> session, {
    bool privateOnly = false,
  }) => SiteEditSaveService(sites).save(
    siteId: siteId,
    apply: session.applyTo,
    changedCardIds: session.changedCardIds,
    privateOnly: privateOnly,
  );

  test('saving a changed trip cover writes it', () async {
    final photo = await addPhoto(diveId: diveId);
    final session = EditSession((await trips.getTripById(tripId))!)
      ..set(tripCoverField, photo);
    await saveTrip(session);
    expect(await rawCover('trips', tripId), photo);

    final clearing = EditSession((await trips.getTripById(tripId))!)
      ..set(tripCoverField, null);
    await saveTrip(clearing);
    expect(await rawCover('trips', tripId), isNull);
  });

  test('saving without a cover change leaves the cover', () async {
    final photo = await addPhoto(diveId: diveId);
    await saveTrip(
      EditSession((await trips.getTripById(tripId))!)
        ..set(tripCoverField, photo),
    );
    await saveTrip(
      EditSession((await trips.getTripById(tripId))!)
        ..set(tripNameField, 'Bonaire spring'),
    );
    expect(await rawCover('trips', tripId), photo);
  });

  test('saving a changed dive cover writes it', () async {
    final photo = await addPhoto(diveId: diveId);
    await saveDive(
      EditSession((await dives.getDiveById(diveId))!)
        ..set(diveCoverField, photo),
    );
    expect(await rawCover('dives', diveId), photo);
  });

  test('a held cover whose photo is gone at Save saves as no cover', () async {
    final first = await addPhoto(diveId: diveId);
    final second = await addPhoto(diveId: diveId);
    await saveDive(
      EditSession((await dives.getDiveById(diveId))!)
        ..set(diveCoverField, first),
    );
    final session = EditSession((await dives.getDiveById(diveId))!)
      ..set(diveCoverField, second);
    // The photo leaves before Save, as a held unlink landing first does.
    await MediaRepository().deleteMultipleMedia([second]);

    await saveDive(session);

    expect(await rawCover('dives', diveId), isNull);
  });

  test('saving a changed site cover writes it', () async {
    final photo = await addPhoto(siteId: siteId);
    await saveSite(
      EditSession((await sites.getSiteById(siteId))!)
        ..set(siteCoverField, photo),
    );
    expect(await rawCover('dive_sites', siteId), photo);
  });

  test('a reader of a library site may save a cover', () async {
    await db.customUpdate(
      "UPDATE dive_sites SET shared_library_id = 'lib-1' WHERE id = ?",
      variables: [Variable(siteId)],
    );
    final photo = await addPhoto(siteId: siteId);
    await saveSite(
      EditSession((await sites.getSiteById(siteId))!)
        ..set(siteCoverField, photo),
      privateOnly: true,
    );
    expect(await rawCover('dive_sites', siteId), photo);
  });
}
