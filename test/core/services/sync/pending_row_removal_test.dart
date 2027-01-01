import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart' hide DiveTank, Tag;
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_tank.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/gear_link.dart';
import 'package:submersion/features/tags/data/repositories/tag_repository.dart';
import 'package:submersion/features/tags/domain/entities/tag.dart';
import 'package:submersion/features/trips/data/repositories/trip_course_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip_course_link.dart';

import '../../../helpers/fake_cloud_storage_provider.dart';
import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_database.dart';

/// A row made or edited here is marked pending until a cloud publish, and a
/// device that syncs only nearby never publishes to one. Another device's
/// removal of the row was skipped for as long as the mark stood, so there it
/// never arrived. Where the row and the removal both carry a clock, the later
/// one wins, as it does between two copies of a row.
///
/// Each device here is a database of its own.
void main() {
  final dives = DiveRepository();
  final tags = TagRepository();
  final sync = SyncRepository();
  final serializer = SyncDataSerializer();

  /// The database of each device that is not at hand.
  final parked = <String, AppDatabase>{};
  late String atHand;

  AppDatabase db() => DatabaseService.instance.database;

  Future<void> startDevice(String id) async {
    await setUpTestDatabase();
    await sync.getDeviceId();
    await db().customStatement(
      "UPDATE sync_metadata SET device_id = ? WHERE id = 'global'",
      [id],
    );
    atHand = id;
  }

  /// Leaves the device at hand for [id], a new and empty one at first. What
  /// happens there is later than all that came before.
  Future<void> onDevice(String id) async {
    parked[atHand] = db();
    // Process-wide, and each device has a clock of its own.
    SyncClock.instance.reset();
    await Future<void>.delayed(const Duration(milliseconds: 5));
    final known = parked.remove(id);
    if (known == null) return startDevice(id);
    atHand = id;
    DatabaseService.instance.setTestDatabase(known);
  }

  setUp(() async {
    SyncClock.instance.reset();
    parked.clear();
    await startDevice('phone');
    await dives.createDive(
      createTestDiveWithBottomTime(id: 'dive', diveNumber: 1),
    );
  });

  tearDown(() async {
    SyncClock.instance.reset();
    for (final database in parked.values) {
      await database.close();
    }
    await tearDownTestDatabase();
  });

  /// What the device at hand sends a nearby one.
  Future<SyncPayload> copy() async => serializer.exportChangeset(
    deviceId: await sync.getDeviceId(),
    hlcWatermark: null,
    deletions: await sync.getAllDeletions(),
  );

  /// Takes [payload] from a nearby device, on one without a cloud.
  Future<void> receive(SyncPayload payload) async {
    final result = await SyncService(
      syncRepository: sync,
      serializer: serializer,
    ).applyNearbyPayload(payload, lastSync: null);
    expect(result.recordsFailed, 0);
    expect(result.conflictsFound, 0);
  }

  /// Hands everything the device at hand holds to [id], and goes there.
  Future<void> sendTo(String id) async {
    final payload = await copy();
    await onDevice(id);
    await receive(payload);
  }

  Future<bool> isPending(String entityType, String id) async =>
      (await sync.getPendingRecords()).any(
        (mark) => mark.entityType == entityType && mark.recordId == id,
      );

  Future<bool> hasDive() async =>
      await serializer.fetchRecord('dives', 'dive') != null;

  Future<void> editNotes(String notes) async {
    final dive = (await dives.getDiveById('dive'))!;
    await dives.updateDive(dive.copyWith(notes: notes));
  }

  Future<String?> notes() async =>
      (await serializer.fetchRecord('dives', 'dive'))?['notes'] as String?;

  test('a tag another device removed goes from the dive tagged here', () async {
    final tag = await tags.createTag(Tag.create(id: 'tag', name: 'Reef'));
    await tags.addTagToDive('dive', tag.id);
    final link = (await db().select(db().diveTags).get()).single.id;
    await sendTo('laptop');
    await tags.removeTagFromDive('dive', tag.id);

    await sendTo('phone');

    expect(await isPending('diveTags', link), isTrue);
    expect(await tags.getTagsForDive('dive'), isEmpty);
  });

  test(
    'a dive another device removed goes from the one that made it',
    () async {
      await sendTo('laptop');
      await dives.deleteDive('dive');

      await sendTo('phone');

      expect(await isPending('dives', 'dive'), isTrue);
      expect(await hasDive(), isFalse);
    },
  );

  test('a dive edited here after the removal stays', () async {
    await sendTo('laptop');
    await dives.deleteDive('dive');
    final removal = await copy();
    await onDevice('phone');
    await editNotes('later');

    await receive(removal);

    expect(await notes(), 'later');
  });

  test('a removal without a clock leaves a dive waiting here alone', () async {
    await sendTo('laptop');
    await dives.deleteDive('dive');
    await db().customStatement(
      'UPDATE deletion_log SET hlc = NULL, origin_hlc = NULL',
    );

    await sendTo('phone');

    expect(await hasDive(), isTrue);
  });

  test('a removed dive comes back with an edit made after the removal, '
      'although its mark still stands here', () async {
    await sendTo('laptop');
    await sendTo('tablet');
    await onDevice('laptop');
    await dives.deleteDive('dive');
    await sendTo('phone');
    expect(await hasDive(), isFalse);
    await onDevice('tablet');
    await editNotes('later');

    await sendTo('phone');

    expect(await notes(), 'later');
  });

  test(
    'a removed dive that comes back has its tag and cylinder again',
    () async {
      final tag = await tags.createTag(Tag.create(id: 'tag', name: 'Reef'));
      await tags.addTagToDive('dive', tag.id);
      final dive = (await dives.getDiveById('dive'))!;
      await dives.updateDive(
        dive.copyWith(tanks: const [DiveTank(id: 'tank')]),
      );
      await sendTo('laptop');
      await sendTo('tablet');
      await onDevice('laptop');
      await dives.deleteDive('dive');
      await sendTo('phone');
      expect(await isPending('diveTanks', 'tank'), isTrue);
      await onDevice('tablet');
      await editNotes('later');

      await sendTo('phone');

      expect(await notes(), 'later');
      expect(await tags.getTagsForDive('dive'), hasLength(1));
      expect((await dives.getDiveById('dive'))!.tanks.map((t) => t.id), [
        'tank',
      ]);
    },
  );

  group('gear another device took off a dive and put back', () {
    const regulator = EquipmentItem(
      id: 'regulator',
      name: 'Regulator',
      type: EquipmentType.regulator,
    );

    Future<void> setGear(List<EquipmentItem> items) async {
      final dive = (await dives.getDiveById('dive'))!;
      await dives.updateDive(dive.copyWith(gear: looseGear(items)));
    }

    Future<List<String>> gear() async => [
      for (final link in await db().select(db().diveEquipment).get())
        link.equipmentId,
    ];

    setUp(() async {
      await EquipmentRepository().createEquipment(regulator);
      await setGear([regulator]);
      await sendTo('laptop');
      await setGear(const []);
      await setGear([regulator]);
    });

    test('stays off once it is taken off here after that', () async {
      await onDevice('phone');
      await setGear(const []);
      await onDevice('laptop');

      await sendTo('phone');
      expect(await gear(), isEmpty);

      await sendTo('laptop');
      expect(await gear(), isEmpty);
    });

    test('comes back when it was taken off here before that', () async {
      await sendTo('phone');

      expect(await gear(), ['regulator']);
    });
  });

  test('a second removal of a row that is gone here is kept, so an older '
      'copy does not bring it back', () async {
    final courses = TripCourseRepository();
    Future<List<TripCourseLink>> links() =>
        courses.getByTripId('trip', diverId: 'ana');
    Future<void> putOnTrip() => courses.applyChanges(const [], [
      TripCourseLink(
        tripId: 'trip',
        courseId: 'rescue',
        days: [DateTime(2027, 3, 7)],
        createdAt: DateTime(2026, 12),
        updatedAt: DateTime(2026, 12),
      ),
    ]);
    Future<void> takeOffTrip() async =>
        courses.applyChanges(await links(), const []);
    await db()
        .into(db().trips)
        .insert(
          TripsCompanion.insert(
            id: 'trip',
            name: 'Raja Ampat',
            startDate: const Value(0),
            endDate: const Value(0),
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    await db()
        .into(db().divers)
        .insert(
          DiversCompanion.insert(
            id: 'ana',
            name: 'Ana',
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    await db()
        .into(db().courses)
        .insert(
          CoursesCompanion.insert(
            id: 'rescue',
            diverId: 'ana',
            name: 'Rescue',
            agency: 'padi',
            startDate: const Value(0),
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    await putOnTrip();
    await sendTo('laptop');
    await takeOffTrip();
    await sendTo('phone');
    expect(await links(), isEmpty);
    await onDevice('laptop');
    await putOnTrip();
    await sendTo('tablet');
    expect(await links(), hasLength(1));
    await onDevice('laptop');
    await takeOffTrip();
    await sendTo('phone');
    await onDevice('tablet');

    await sendTo('phone');

    expect(await links(), isEmpty);
  });

  test('a dive removed here comes back with a later edit too', () async {
    await sendTo('laptop');
    await onDevice('phone');
    await dives.deleteDive('dive');
    expect(await isPending('dives', 'dive'), isTrue);
    await onDevice('laptop');
    await editNotes('later');

    await sendTo('phone');

    expect(await notes(), 'later');
  });

  test('a copy from before the removal does not bring it back', () async {
    await sendTo('laptop');
    final before = await copy();
    await dives.deleteDive('dive');
    await sendTo('phone');

    await receive(before);

    expect(await hasDive(), isFalse);
  });

  test('over a cloud, a removal later than an unsent edit leaves both devices '
      'alike', () async {
    final cloud = FakeCloudStorageProvider();
    Future<void> syncCloud() async {
      final result = await SyncService(
        syncRepository: sync,
        serializer: serializer,
        cloudProvider: cloud,
      ).performSync();
      expect(result.status, SyncResultStatus.success);
    }

    await syncCloud();
    await onDevice('laptop');
    await syncCloud();
    expect(await hasDive(), isTrue);
    await onDevice('phone');
    await editNotes('offline');
    await onDevice('laptop');
    await dives.deleteDive('dive');
    await syncCloud();

    await onDevice('phone');
    await syncCloud();
    expect(await hasDive(), isFalse);

    await onDevice('laptop');
    await syncCloud();
    expect(await hasDive(), isFalse);
  });
}
