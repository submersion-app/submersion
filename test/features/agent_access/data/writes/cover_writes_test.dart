import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart' show DayType;
import 'package:submersion/core/database/database.dart' hide Dive;
import 'package:submersion/core/services/shared_library/library_edit_stamper.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';
import 'package:submersion/features/agent_access/data/writes/write_catalog.dart';
import 'package:submersion/features/agent_access/domain/agent_tool_error.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_observation_repository.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_observation.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/trips/data/repositories/itinerary_day_repository.dart';
import 'package:submersion/features/trips/domain/entities/itinerary_day.dart';

import '../../../../helpers/test_database.dart';
import '../records/record_harness.dart';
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
    String? trip,
    String? gear,
    String? checkIn,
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
        tripId: trip,
        equipmentId: gear,
        observationId: checkIn,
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

  /// The harness applies a blocked plan too, so this insists on a clear one.
  Future<void> choose(String entity, String id, String? media) async {
    final plan = await h.preview([
      updateOp(entity, id, {'cover_media_id': media}),
    ]);
    expect(plan.items.single.block?.detail, isNull);
    await h.apply(plan);
  }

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

    // The cover picker offers the profile in use the photos of its own dives
    // at a site another profile shares.
    test('one shared by its owner takes the active profile\'s photo', () async {
      final theirs = (await h.run([
        createOp('sites', {
          'name': 'Karpata',
          'is_shared': true,
        }, diver: kDiverB),
      ])).created.single.id;
      await db.customStatement("UPDATE dives SET site_id = ? WHERE id = 'd1'", [
        theirs,
      ]);
      final mine = await photo(dive: 'd1', caption: 'Turtle');

      final plan = await h.preview([
        updateOp('sites', theirs, {'cover_media_id': mine}),
      ]);
      expect(plan.items.single.block, isNull);
      expect(plan.items.single.names[mine], 'Turtle');
      await h.apply(plan);

      expect(await cover('sites', theirs), mine);
    });

    test('one its owner keeps private does not', () async {
      final theirs = (await h.run([
        createOp('sites', {'name': 'Karpata'}, diver: kDiverB),
      ])).created.single.id;
      await db.customStatement("UPDATE dives SET site_id = ? WHERE id = 'd1'", [
        theirs,
      ]);

      final block = await blockOf('sites', theirs, await photo(dive: 'd1'));

      expect(block?.reason, BlockReason.otherProfileReference);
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

  group('a dive', () {
    test('takes a photo of its own, and null clears it', () async {
      final own = await photo(dive: 'd1');

      await choose('dives', 'd1', own);
      expect(await cover('dives', 'd1'), own);

      await choose('dives', 'd1', null);
      expect(await cover('dives', 'd1'), isNull);
    });

    test('is refused another dive\'s photo', () async {
      await h.dive('d3');
      final block = await blockOf('dives', 'd1', await photo(dive: 'd3'));
      expect(block?.reason, BlockReason.invalidValue);
    });

    test('has no cover to choose while it is being created', () async {
      final loose = await photo();
      final plan = await h.preview([
        createOp('dives', {
          'date_time': '2024-03-15T09:00:00Z',
          'cover_media_id': loose,
        }),
      ]);
      expect(plan.items.single.block?.reason, BlockReason.notPermitted);
    });

    test('a cover alone leaves the rest of the dive as it was', () async {
      final own = await photo(dive: 'd1');
      final before = await rest('dives', 'd1');

      await choose('dives', 'd1', own);

      expect(await rest('dives', 'd1'), before);
    });

    test('a cover and notes save together and revert together', () async {
      final first = await photo(dive: 'd1');
      final second = await photo(dive: 'd1');
      await h.run([
        updateOp('dives', 'd1', {'cover_media_id': first, 'notes': 'Old'}),
      ]);

      final change = await h.run([
        updateOp('dives', 'd1', {'cover_media_id': second, 'notes': 'New'}),
      ]);
      expect(await cover('dives', 'd1'), second);
      expect((await h.one('dives', 'd1'))!['notes'], 'New');

      await h.revert(change);
      expect(await cover('dives', 'd1'), first);
      expect((await h.one('dives', 'd1'))!['notes'], 'Old');
    });
  });

  group('a trip', () {
    late String trip;

    Future<String> tripNamed(String name, {String? parent}) => make('trips', {
      'name': name,
      'start_date': '2024-03-10',
      'end_date': '2024-03-20',
      'parent_trip_id': ?parent,
    });

    Future<void> putOn(String dive, String trip) => h.run([
      {
        ...updateOp('dives', dive, const {}),
        'relations': {
          'trip': {
            'set': [trip],
          },
        },
      },
    ]);

    setUp(() async => trip = await tripNamed('Bonaire'));

    test('takes a photo of its own, and null clears it', () async {
      final own = await photo(trip: trip);

      await choose('trips', trip, own);
      expect(await cover('trips', trip), own);

      await choose('trips', trip, null);
      expect(await cover('trips', trip), isNull);
    });

    test('takes a photo of a dive on it or on its side trip', () async {
      final side = await tripNamed('Klein Bonaire', parent: trip);
      await h.dive('d3');
      await putOn('d1', trip);
      await putOn('d3', side);

      for (final dive in ['d1', 'd3']) {
        final there = await photo(dive: dive);
        await choose('trips', trip, there);
        expect(await cover('trips', trip), there, reason: dive);
      }
    });

    test('one shared by its owner takes the active profile\'s photo', () async {
      final theirs = (await h.run([
        createOp('trips', {
          'name': 'Curacao',
          'start_date': '2024-03-10',
          'end_date': '2024-03-20',
          'is_shared': true,
        }, diver: kDiverB),
      ])).created.single.id;
      await db.customStatement("UPDATE dives SET trip_id = ? WHERE id = 'd1'", [
        theirs,
      ]);
      final mine = await photo(dive: 'd1');

      await choose('trips', theirs, mine);

      expect(await cover('trips', theirs), mine);
    });

    test('is refused a photo of a dive that is not on it', () async {
      final block = await blockOf('trips', trip, await photo(dive: 'd1'));
      expect(block?.reason, BlockReason.invalidValue);
    });

    test('has no cover to choose while it is being created', () async {
      final loose = await photo();
      final plan = await h.preview([
        createOp('trips', {'name': 'New', 'cover_media_id': loose}),
      ]);
      expect(plan.items.single.block?.reason, BlockReason.notPermitted);
    });

    test('a cover alone leaves the rest of the trip as it was', () async {
      final own = await photo(trip: trip);
      final before = await rest('trips', trip);

      await choose('trips', trip, own);

      expect(await rest('trips', trip), before);
    });

    // The trip save drops an empty day outside the trip's dates, which a
    // sync can bring; a cover alone never runs that save.
    test('a cover alone claims no itinerary day', () async {
      final at = DateTime.utc(2024, 3, 1);
      await ItineraryDayRepository().saveAll([
        ItineraryDay(
          id: 'outside',
          tripId: trip,
          dayNumber: 1,
          date: DateTime.utc(2024, 4, 20),
          dayType: DayType.diveDay,
          createdAt: at,
          updatedAt: at,
        ),
      ]);
      final own = await photo(trip: trip);

      Future<Map<String, int>> parts(Map<String, Object?> fields) async =>
          (await h.preview([
            updateOp('trips', trip, fields),
          ])).items.single.reach.parts;

      expect(await parts({'name': 'Curacao'}), {'trip_itinerary_days': 1});
      expect(await parts({'cover_media_id': own}), isEmpty);
    });

    test('a cover and a new name save together', () async {
      final own = await photo(trip: trip);
      await h.run([
        updateOp('trips', trip, {'cover_media_id': own, 'name': 'Curacao'}),
      ]);
      expect(await cover('trips', trip), own);
      expect((await h.one('trips', trip))!['name'], 'Curacao');
    });
  });

  group('a gear item', () {
    late String item;

    setUp(
      () async =>
          item = await make('equipment', {'name': 'Reg', 'type': 'regulator'}),
    );

    test('takes a photo that identifies it, and null clears it', () async {
      final own = await photo(gear: item);

      await choose('equipment', item, own);
      expect(await cover('equipment', item), own);

      await choose('equipment', item, null);
      expect(await cover('equipment', item), isNull);
    });

    // A photo of the item may also be on a dive of the profile using it.
    test('one shared by its owner takes the active profile\'s photo', () async {
      final theirs = (await h.run([
        createOp('equipment', {
          'name': 'Loaner',
          'type': 'regulator',
        }, diver: kDiverB),
      ])).created.single.id;
      final own = await photo(dive: 'd1', gear: theirs);
      expect(
        (await blockOf('equipment', theirs, own))?.reason,
        BlockReason.otherProfileReference,
      );

      await h.run([
        {
          ...updateOp('equipment', theirs, const {}),
          'relations': {
            'shared_with': {
              'add': [kDiverA],
            },
          },
        },
      ]);
      await choose('equipment', theirs, own);

      expect(await cover('equipment', theirs), own);
    });

    test('is refused a video, a check-in photo or another item\'s', () async {
      final other = await make('equipment', {
        'name': 'Spare',
        'type': 'regulator',
      });
      final checkIn = (await EquipmentObservationRepository().create(
        equipmentId: item,
        observedAt: DateTime.utc(2024, 3, 14),
        status: ObservationStatus.ok,
      )).id;
      for (final (why, media) in [
        ('video', await photo(gear: item, type: MediaType.video)),
        ('check-in', await photo(gear: item, checkIn: checkIn)),
        ('other item', await photo(gear: other)),
      ]) {
        final block = await blockOf('equipment', item, media);
        expect(block?.reason, BlockReason.invalidValue, reason: why);
      }
    });

    test('has no cover to choose while it is being created', () async {
      final loose = await photo();
      final plan = await h.preview([
        createOp('equipment', {
          'name': 'New',
          'type': 'regulator',
          'cover_media_id': loose,
        }),
      ]);
      expect(plan.items.single.block?.reason, BlockReason.notPermitted);
    });

    test('a cover alone leaves the rest of the item as it was', () async {
      final own = await photo(gear: item);
      final before = await rest('equipment', item);

      await choose('equipment', item, own);

      expect(await rest('equipment', item), before);
    });

    test('a cover and a new name save together', () async {
      final own = await photo(gear: item);
      await h.run([
        updateOp('equipment', item, {'cover_media_id': own, 'name': 'Reg 2'}),
      ]);
      expect(await cover('equipment', item), own);
      expect((await h.one('equipment', item))!['name'], 'Reg 2');
    });
  });
}
