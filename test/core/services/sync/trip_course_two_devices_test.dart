import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/hlc.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/features/trips/data/repositories/trip_course_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip_course_link.dart';

import '../../../helpers/fake_cloud_storage_provider.dart';
import '../../../helpers/test_database.dart';

/// The same course put on the same trip on two devices before they meet
/// (issue #5913). Each device here is a database of its own that shares one
/// cloud.
void main() {
  late FakeCloudStorageProvider cloud;
  final repository = TripCourseRepository();
  DateTime mar(int day) => DateTime(2027, 3, day);

  AppDatabase db() => DatabaseService.instance.database;

  /// The database of each device that is not at hand.
  final parked = <String, AppDatabase>{};
  late String atHand;

  setUp(() async {
    // Process-wide: a stamp an earlier file received would outrank these.
    SyncClock.instance.reset();
    cloud = FakeCloudStorageProvider();
    parked.clear();
    atHand = 'none';
    await setUpTestDatabase();
  });

  tearDown(() async {
    SyncClock.instance.reset();
    for (final database in parked.values) {
      await database.close();
    }
    await tearDownTestDatabase();
  });

  /// Leaves the device at hand for [id], a new and empty one at first.
  Future<void> onDevice(String id) async {
    parked[atHand] = db();
    atHand = id;
    final known = parked.remove(id);
    if (known != null) {
      DatabaseService.instance.setTestDatabase(known);
      return;
    }
    await setUpTestDatabase();
    await SyncRepository().getDeviceId();
    await db().customStatement(
      "UPDATE sync_metadata SET device_id = ? WHERE id = 'global'",
      [id],
    );
  }

  Future<void> sync() async {
    final result = await SyncService(
      syncRepository: SyncRepository(),
      serializer: SyncDataSerializer(),
      cloudProvider: cloud,
    ).performSync();
    expect(result.status, SyncResultStatus.success);
    expect(result.conflictsFound, 0);
  }

  /// The trip and the course, which both devices already have.
  Future<void> haveTripAndCourse() async {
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
  }

  Future<List<TripCourseLink>> links() =>
      repository.getByTripId('trip', diverId: 'ana');

  Future<void> putOnTrip(List<DateTime> days) =>
      repository.applyChanges(const [], [
        TripCourseLink(
          tripId: 'trip',
          courseId: 'rescue',
          days: days,
          createdAt: DateTime(2026, 12),
          updatedAt: DateTime(2026, 12),
        ),
      ]);

  /// Device b put the course on the trip with March 7 and published it, then
  /// device a did so with March 4 and has not synced yet.
  Future<void> bothPutItOn() async {
    await onDevice('device-b');
    await haveTripAndCourse();
    await putOnTrip([mar(7)]);
    await sync();
    await onDevice('device-a');
    await haveTripAndCourse();
    await putOnTrip([mar(4)]);
  }

  test('a course taken off after they met stays off on a new device', () async {
    await bothPutItOn();
    await sync();
    await repository.applyChanges(await links(), const []);
    await sync();

    await onDevice('device-c');
    await sync();

    expect(await db().select(db().courses).get(), hasLength(1));
    expect(await links(), isEmpty);
  });

  test('the days chosen last stand, on one link', () async {
    await bothPutItOn();
    await sync();
    expect((await links()).single.days, [mar(4)]);

    await onDevice('device-c');
    await sync();
    expect((await links()).single.days, [mar(4)]);
  });

  test("the other device's days stand when it chose them last", () async {
    await bothPutItOn();
    await db()
        .update(db().tripCourses)
        .write(
          TripCoursesCompanion(hlc: Value(const Hlc(1, 0, 'a').toString())),
        );
    await sync();

    expect((await links()).single.days, [mar(7)]);
  });

  test('a course taken off and put back is on a new device', () async {
    await bothPutItOn();
    await sync();
    await repository.applyChanges(await links(), const []);
    await sync();
    await putOnTrip([mar(9)]);
    await sync();
    expect((await links()).single.days, [mar(9)]);

    await onDevice('device-c');
    await sync();
    expect((await links()).single.days, [mar(9)]);
  });

  Future<void> takeOff() async =>
      repository.applyChanges(await links(), const []);

  Future<void> expectDaysOn(String device, List<DateTime>? days) async {
    await onDevice(device);
    await sync();
    expect(await db().select(db().courses).get(), hasLength(1));
    expect([for (final l in await links()) l.days], [?days], reason: device);
  }

  test('a course taken off a second time stays off every device', () async {
    await bothPutItOn();
    await sync();
    await takeOff();
    await sync();
    // These two read the first removal; the devices that come later do not.
    await expectDaysOn('device-c', null);
    await expectDaysOn('device-b', null);

    await onDevice('device-a');
    await putOnTrip([mar(9)]);
    await sync();
    await expectDaysOn('device-d', [mar(9)]);
    await expectDaysOn('device-b', [mar(9)]);
    // Device b takes it off: its log is read before the one of device a,
    // which put it back on.
    await takeOff();
    await sync();

    for (final device in ['device-c', 'device-a', 'device-d', 'device-e']) {
      await expectDaysOn(device, null);
    }
  });

  test('a link not yet published goes with a later removal', () async {
    await onDevice('device-b');
    await haveTripAndCourse();
    await putOnTrip([mar(7)]);
    await onDevice('device-a');
    await haveTripAndCourse();
    await putOnTrip([mar(4)]);
    await sync();
    await takeOff();
    await sync();

    for (final device in ['device-b', 'device-a', 'device-c']) {
      await expectDaysOn(device, null);
    }
  });

  test('a course put back elsewhere replaces an unpublished change', () async {
    await onDevice('device-a');
    await haveTripAndCourse();
    // Enough beside the link that each sync publishes a changeset of its own,
    // so the removal and the new link are read one after the other.
    for (var i = 0; i < 200; i++) {
      await db().customStatement(
        'INSERT INTO buddies (id, name, created_at, updated_at) '
        'VALUES (?, ?, 0, 0)',
        ['buddy-$i', 'Buddy $i'],
      );
    }
    await putOnTrip([mar(4)]);
    await sync();
    await onDevice('device-b');
    await haveTripAndCourse();
    await sync();
    final loaded = await links();
    await repository.applyChanges(loaded, [
      loaded.single.copyWith(days: [mar(5)]),
    ]);
    await onDevice('device-a');
    await repository.applyChanges(await links(), const []);
    await sync();
    await putOnTrip([mar(7)]);
    await sync();
    await onDevice('device-b');
    await sync();
    expect((await links()).single.days, [mar(7)]);
  });

  test('days chosen after a removal keep the course, before they are '
      'published too', () async {
    await bothPutItOn();
    await sync();
    await onDevice('device-b');
    await sync();
    await onDevice('device-a');
    await takeOff();
    await sync();
    await onDevice('device-b');
    final loaded = await links();
    await repository.applyChanges(loaded, [
      loaded.single.copyWith(days: [mar(8)]),
    ]);

    for (final device in ['device-b', 'device-a', 'device-c']) {
      await expectDaysOn(device, [mar(8)]);
    }
  });
}
