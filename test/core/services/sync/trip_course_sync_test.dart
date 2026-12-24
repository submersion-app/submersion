import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';

import '../../../helpers/test_database.dart';

/// The courses a diver takes on a trip sync as `tripCourses` (issue #5913).
void main() {
  late AppDatabase db;
  late SyncDataSerializer serializer;

  setUp(() async {
    db = await setUpTestDatabase();
    serializer = SyncDataSerializer();
    await db
        .into(db.trips)
        .insert(
          TripsCompanion.insert(
            id: 'trip-1',
            name: 'Raja Ampat',
            startDate: const Value(0),
            endDate: const Value(0),
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    await db
        .into(db.divers)
        .insert(
          DiversCompanion.insert(
            id: 'diver-1',
            name: 'Ana',
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    await db
        .into(db.courses)
        .insert(
          CoursesCompanion.insert(
            id: 'course-1',
            diverId: 'diver-1',
            name: 'Rescue',
            agency: 'padi',
            startDate: const Value(0),
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    await db
        .into(db.tripCourses)
        .insert(
          TripCoursesCompanion.insert(
            id: 'link-1',
            tripId: 'trip-1',
            courseId: 'course-1',
            createdAt: 1,
            updatedAt: 1,
          ),
        );
  });

  tearDown(tearDownTestDatabase);

  test('export, fetch, upsert, and delete round-trip', () async {
    final record = await serializer.fetchRecord('tripCourses', 'link-1');
    expect(record, isNotNull);
    expect(record!['courseId'], 'course-1');
    expect(record['days'], isNull);

    // Remote days merge over the local row.
    await serializer.upsertRecord('tripCourses', {
      ...record,
      'days': '["2027-03-05"]',
      'updatedAt': 2,
    });
    final merged = await serializer.fetchRecord('tripCourses', 'link-1');
    expect(merged!['days'], '["2027-03-05"]');

    expect(await serializer.recordIdsFor('tripCourses'), contains('link-1'));

    await serializer.deleteRecord('tripCourses', 'link-1');
    expect(await serializer.fetchRecord('tripCourses', 'link-1'), isNull);
  });

  test('a batch read answers the links it holds, by id', () async {
    final held = await serializer.fetchRecords('tripCourses', [
      'link-1',
      'link-unknown',
    ]);
    expect(held.keys, ['link-1']);
    expect(held['link-1']!['courseId'], 'course-1');
  });

  test('the delta export filters on the row own hlc', () async {
    await (db.update(
      db.tripCourses,
    )..where((t) => t.id.equals('link-1'))).write(
      const TripCoursesCompanion(hlc: Value('2026-12-01T00:00:00.000-0000')),
    );

    Future<int> changesetCount(String? watermark) async {
      final payload = await serializer.exportChangeset(
        deviceId: 'device-1',
        hlcWatermark: watermark,
        deletions: const [],
      );
      return payload.data.tripCourses.length;
    }

    expect(await changesetCount(null), 1);
    expect(await changesetCount('2026-12-02T00:00:00.000-0000'), 0);
    expect(await changesetCount('2026-11-30T00:00:00.000-0000'), 1);
  });

  test('a batch writes over the links it holds and adds the rest', () async {
    final record = await serializer.fetchRecord('tripCourses', 'link-1');
    await db
        .into(db.trips)
        .insert(
          TripsCompanion.insert(
            id: 'trip-2',
            name: 'Malta',
            startDate: const Value(0),
            endDate: const Value(0),
            createdAt: 1,
            updatedAt: 1,
          ),
        );

    await serializer.upsertRecords('tripCourses', [
      {...record!, 'days': '["2027-03-09"]', 'updatedAt': 3},
      {...record, 'id': 'link-2', 'tripId': 'trip-2'},
    ]);

    final held = await serializer.fetchRecords('tripCourses', [
      'link-1',
      'link-2',
    ]);
    expect(held['link-1']!['days'], '["2027-03-09"]');
    expect(held['link-2']!['tripId'], 'trip-2');

    // Days cleared on the other device are cleared here.
    await serializer.upsertRecords('tripCourses', [record]);
    final cleared = await serializer.fetchRecord('tripCourses', 'link-1');
    expect(cleared!['days'], isNull);
  });

  test('the payload carries the links under its key', () {
    final data = SyncData.fromJson({
      'tripCourses': [
        {'id': 'link-2'},
      ],
    });
    expect(data.tripCourses.single['id'], 'link-2');
    expect(data.toJson()['tripCourses'], hasLength(1));
  });

  test('is registered as an hlc target with an updatedAt flag', () {
    expect(SyncRepository.hlcTargets['tripCourses']!.table, 'trip_courses');
    expect(SyncService.entityHasUpdatedAt['tripCourses'], isTrue);
  });
}
