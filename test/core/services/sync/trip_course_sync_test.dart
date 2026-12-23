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
            startDate: 0,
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

  group('two devices that put a course on the same trip', () {
    Future<List<String>> linkIds() async => [
      for (final r in await db.select(db.tripCourses).get()) r.id,
    ];

    Map<String, dynamic> peerCopy(String id, {String? days}) => {
      'id': id,
      'tripId': 'trip-1',
      'courseId': 'course-1',
      'days': days,
      'createdAt': 2,
      'updatedAt': 2,
      'hlc': null,
    };

    test('settle on the peer copy when its id is lower', () async {
      await serializer.upsertRecord(
        'tripCourses',
        peerCopy('link-0', days: '["2027-03-07"]'),
      );
      expect(await linkIds(), ['link-0']);
      final kept = await serializer.fetchRecord('tripCourses', 'link-0');
      expect(kept!['days'], '["2027-03-07"]');
    });

    test('keep the local copy when its id is lower', () async {
      await serializer.upsertRecord('tripCourses', peerCopy('link-9'));
      expect(await linkIds(), ['link-1']);
    });

    test('settle on the lowest id within one batch too', () async {
      await serializer.upsertRecords('tripCourses', [
        peerCopy('link-5'),
        peerCopy('link-0', days: '["2027-03-07"]'),
      ]);
      expect(await linkIds(), ['link-0']);
    });

    Future<void> stampLocal({String? days, String? hlc}) async {
      await (db.update(db.tripCourses)..where((t) => t.id.equals('link-1')))
          .write(TripCoursesCompanion(days: Value(days), hlc: Value(hlc)));
    }

    const older = '2026-12-01T00:00:00.000-0000';
    const newer = '2026-12-02T00:00:00.000-0000';

    test('keep newer days from the copy that gives way', () async {
      // Marking stamps the row's own clock, so the stamp comes after it.
      await SyncRepository().markRecordPending(
        entityType: 'tripCourses',
        recordId: 'link-1',
        localUpdatedAt: 1,
      );
      await stampLocal(days: '["2027-03-04"]', hlc: newer);
      await serializer.upsertRecord('tripCourses', {
        ...peerCopy('link-0'),
        'hlc': older,
      });
      expect(await linkIds(), ['link-0']);
      final kept = await serializer.fetchRecord('tripCourses', 'link-0');
      expect(kept!['days'], '["2027-03-04"]');
      // The days chosen here still go out, under the id that survived.
      final marks = await db
          .customSelect(
            'SELECT record_id FROM sync_records '
            "WHERE entity_type = 'tripCourses'",
          )
          .get();
      expect(marks.map((r) => r.read<String>('record_id')), ['link-0']);
    });

    test('take newer days from the copy that is skipped', () async {
      await stampLocal(hlc: older);
      await serializer.upsertRecord('tripCourses', {
        ...peerCopy('link-9', days: '["2027-03-07"]'),
        'hlc': newer,
      });
      expect(await linkIds(), ['link-1']);
      final kept = await serializer.fetchRecord('tripCourses', 'link-1');
      expect(kept!['days'], '["2027-03-07"]');
    });

    test('take the newest days within one batch', () async {
      await stampLocal(hlc: older);
      await serializer.upsertRecords('tripCourses', [
        {...peerCopy('link-0'), 'hlc': older},
        {...peerCopy('link-5', days: '["2027-03-08"]'), 'hlc': newer},
      ]);
      expect(await linkIds(), ['link-0']);
      final kept = await serializer.fetchRecord('tripCourses', 'link-0');
      expect(kept!['days'], '["2027-03-08"]');
    });

    test('still update a copy arriving again under its own id', () async {
      await serializer.upsertRecords('tripCourses', [
        {...peerCopy('link-1'), 'days': '["2027-03-09"]', 'updatedAt': 3},
      ]);
      final row = await serializer.fetchRecord('tripCourses', 'link-1');
      expect(row!['days'], '["2027-03-09"]');
    });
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
