import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/courses/data/repositories/course_repository.dart';
import 'package:submersion/features/trips/data/repositories/trip_course_repository.dart';
import 'package:submersion/features/trips/data/repositories/trip_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip_course_link.dart';

import '../../../../helpers/test_database.dart';

/// The courses put on a trip (issue #5913), and the dives that put one there
/// by themselves.
void main() {
  late AppDatabase db;
  late TripCourseRepository repository;
  final t0 = DateTime(2026, 12, 1);
  DateTime mar(int day) => DateTime(2027, 3, day);

  TripCourseLink link(
    String courseId, {
    String tripId = 'trip',
    List<DateTime> days = const [],
  }) => TripCourseLink(
    tripId: tripId,
    courseId: courseId,
    days: days,
    createdAt: t0,
    updatedAt: t0,
  );

  String idOf(String courseId, {String tripId = 'trip'}) =>
      tripCourseLinkId(tripId: tripId, courseId: courseId);

  Future<List<String>> ids(String sql) async => [
    for (final r
        in await db
            .customSelect(
              sql,
              variables: const [Variable<String>(tripCourseEntity)],
            )
            .get())
      r.read<String>('record_id'),
  ];

  Future<List<String>> pendingIds() => ids(
    'SELECT record_id FROM sync_records '
    "WHERE entity_type = ? AND sync_status = 'pending'",
  );

  Future<List<String>> tombstones() =>
      ids('SELECT record_id FROM deletion_log WHERE entity_type = ?');

  Future<List<TripCourseLink>> stored([String diverId = 'ana']) =>
      repository.getByTripId('trip', diverId: diverId);

  Future<void> insertTrip(String id, {String? parent}) => db
      .into(db.trips)
      .insert(
        TripsCompanion.insert(
          id: id,
          name: id,
          startDate: const Value(0),
          endDate: const Value(0),
          parentTripId: Value(parent),
          createdAt: 1,
          updatedAt: 1,
        ),
      );

  Future<void> insertCourse(String id, String diverId) => db
      .into(db.courses)
      .insert(
        CoursesCompanion.insert(
          id: id,
          diverId: diverId,
          name: id,
          agency: 'padi',
          startDate: const Value(0),
          createdAt: 0,
          updatedAt: 0,
        ),
      );

  /// A dive on [tripId] at 23:30 of [day] March 2027, its wall clock stored
  /// as UTC like every dive.
  Future<void> insertDive(
    String id,
    int day, {
    String tripId = 'trip',
    List<String> courses = const [],
    String? representative,
    bool planned = false,
  }) async {
    final at = DateTime.utc(2027, 3, day, 23, 30).millisecondsSinceEpoch;
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: id,
            diverId: const Value('ana'),
            tripId: Value(tripId),
            courseId: Value(representative),
            diveDateTime: at,
            entryTime: Value(at),
            isPlanned: Value(planned),
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    for (final course in courses) {
      await db
          .into(db.diveCourses)
          .insert(
            DiveCoursesCompanion.insert(
              id: '$id-$course',
              diveId: id,
              courseId: course,
              createdAt: 0,
            ),
          );
    }
  }

  setUp(() async {
    db = await setUpTestDatabase();
    repository = TripCourseRepository();
    for (final id in ['ana', 'ben']) {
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
    await insertTrip('trip');
    await insertTrip('side', parent: 'trip');
    await insertCourse('rescue', 'ana');
    await insertCourse('deep', 'ana');
    await insertCourse('bens', 'ben');
  });

  tearDown(tearDownTestDatabase);

  group('applyChanges', () {
    test('adds links with their days', () async {
      final wrote = await repository.applyChanges(const [], [
        link('rescue', days: [mar(16), mar(15)]),
        link('deep'),
      ]);

      expect(wrote, isTrue);
      final rows = {for (final l in await stored()) l.courseId: l};
      expect(rows.keys, unorderedEquals(['rescue', 'deep']));
      expect(rows['rescue']!.days, [mar(15), mar(16)]);
      expect(rows['deep']!.days, isEmpty);
      expect(rows['rescue']!.createdAt, t0);
      expect(
        await pendingIds(),
        unorderedEquals([idOf('rescue'), idOf('deep')]),
      );
      expect(await repository.getById(idOf('rescue')), rows['rescue']);
      expect(await repository.getById('none'), isNull);
    });

    test('changes the days, and clears them', () async {
      await repository.applyChanges(const [], [
        link('rescue', days: [mar(15)]),
      ]);
      var rows = await stored();
      expect(
        await repository.applyChanges(rows, [
          rows.single.copyWith(days: [mar(17)]),
        ]),
        isTrue,
      );
      rows = await stored();
      expect(rows.single.days, [mar(17)]);

      await repository.applyChanges(rows, [
        rows.single.copyWith(days: const []),
      ]);
      expect((await stored()).single.days, isEmpty);
    });

    test('removes a link and tombstones it', () async {
      await repository.applyChanges(const [], [link('rescue'), link('deep')]);
      final loaded = await stored();

      await repository.applyChanges(loaded, [
        for (final l in loaded)
          if (l.courseId == 'deep') l,
      ]);

      expect((await stored()).single.courseId, 'deep');
      expect(await tombstones(), [idOf('rescue')]);
    });

    test('an unchanged list writes nothing', () async {
      await repository.applyChanges(const [], [link('rescue')]);
      final loaded = await stored();

      expect(await repository.applyChanges(loaded, loaded), isFalse);
    });

    test('a pair stored meanwhile is joined, not added twice', () async {
      await repository.applyChanges(const [], [
        link('rescue', days: [mar(15)]),
      ]);

      await repository.applyChanges(const [], [
        link('rescue', days: [mar(16)]),
      ]);

      expect((await stored()).single.days, [mar(15), mar(16)]);
      expect(await pendingIds(), [idOf('rescue')]);
    });

    test('a pair stored meanwhile with those days writes nothing', () async {
      await repository.applyChanges(const [], [
        link('rescue', days: [mar(15)]),
      ]);

      expect(
        await repository.applyChanges(const [], [link('rescue')]),
        isFalse,
      );
    });

    test('a day another device added or removed stands', () async {
      await repository.applyChanges(const [], [
        link('rescue', days: [mar(13), mar(14)]),
      ]);
      final loaded = await stored();
      await repository.applyChanges(loaded, [
        loaded.single.copyWith(days: [mar(14), mar(16)]),
      ]);

      await repository.applyChanges(loaded, [
        loaded.single.copyWith(days: [mar(13), mar(15)]),
      ]);

      expect((await stored()).single.days, [mar(15), mar(16)]);
    });

    test('removing a link already gone writes nothing', () async {
      await repository.applyChanges(const [], [link('rescue')]);
      final loaded = await stored();
      await repository.applyChanges(loaded, const []);

      expect(await repository.applyChanges(loaded, const []), isFalse);
    });

    test('a course removed and added again in one save is kept', () async {
      await repository.applyChanges(const [], [
        link('rescue', days: [mar(15)]),
      ]);

      await repository.applyChanges(await stored(), [link('rescue')]);

      expect((await stored()).single.days, isEmpty);
      expect(await tombstones(), isEmpty);
    });

    test('a course removed and put back later is removed nowhere', () async {
      await repository.applyChanges(const [], [link('rescue')]);
      await repository.applyChanges(await stored(), const []);
      expect(await tombstones(), [idOf('rescue')]);

      await repository.applyChanges(const [], [
        link('rescue', days: [mar(16)]),
      ]);

      expect((await stored()).single.days, [mar(16)]);
      expect(await tombstones(), isEmpty);
      expect(await pendingIds(), [idOf('rescue')]);
    });

    test('a course or trip deleted meanwhile is skipped', () async {
      final wrote = await repository.applyChanges(const [], [
        link('gone'),
        link('rescue', tripId: 'gone'),
      ]);

      expect(wrote, isFalse);
      expect(await pendingIds(), isEmpty);
    });

    test('a link deleted meanwhile is not brought back by a day', () async {
      await repository.applyChanges(const [], [link('rescue')]);
      final loaded = await stored();
      await repository.applyChanges(loaded, const []);

      final wrote = await repository.applyChanges(loaded, [
        loaded.single.copyWith(days: [mar(15)]),
      ]);

      expect(wrote, isFalse);
      expect(await stored(), isEmpty);
    });

    test("another diver's link is not read or touched", () async {
      await repository.applyChanges(const [], [
        link('bens', days: [mar(14)]),
        link('rescue'),
      ]);
      expect((await stored()).single.courseId, 'rescue');

      await repository.applyChanges(await stored(), const []);

      final bens = (await stored('ben')).single;
      expect(bens.courseId, 'bens');
      expect(bens.days, [mar(14)]);
      expect(await tombstones(), [idOf('rescue')]);
    });
  });

  test("a trip's links with its side trips'", () async {
    await repository.applyChanges(const [], [
      link('rescue'),
      link('deep', tripId: 'side'),
      link('bens', tripId: 'side'),
    ]);

    final links = await repository.getWithSideTrips('trip', diverId: 'ana');
    expect(links.map((l) => l.courseId), unorderedEquals(['rescue', 'deep']));
    expect(
      (await repository.getWithSideTrips(
        'side',
        diverId: 'ana',
      )).map((l) => l.courseId),
      ['deep'],
    );
    expect((await repository.getByCourseId('rescue')).map((l) => l.tripId), [
      'trip',
    ]);
  });

  group('dive days', () {
    setUp(() async {
      await insertDive('linked', 13, courses: ['rescue', 'deep']);
      await insertDive('side', 14, tripId: 'side', courses: ['rescue']);
      await insertDive('old', 15, representative: 'rescue');
      // The column of a dive with junction rows is only one of its courses.
      await insertDive('both', 16, courses: ['deep'], representative: 'rescue');
      await insertDive('plan', 17, courses: ['rescue'], planned: true);
      await insertDive('none', 18);
      await insertDive('bens', 19, courses: ['bens']);
    });

    test('of a trip and its side trips, plans left out', () async {
      final days = await repository.diveDaysForTrip('trip', diverId: 'ana');

      expect(days.toSet(), {
        (courseId: 'rescue', tripId: 'trip', day: mar(13)),
        (courseId: 'deep', tripId: 'trip', day: mar(13)),
        (courseId: 'rescue', tripId: 'side', day: mar(14)),
        (courseId: 'rescue', tripId: 'trip', day: mar(15)),
        (courseId: 'deep', tripId: 'trip', day: mar(16)),
      });
    });

    test('of a course, on each trip it was dived on', () async {
      await insertDive('home', 20, tripId: 'side', courses: ['deep']);

      final days = await repository.diveDaysForCourse('deep');

      expect(days.toSet(), {
        (courseId: 'deep', tripId: 'trip', day: mar(13)),
        (courseId: 'deep', tripId: 'trip', day: mar(16)),
        (courseId: 'deep', tripId: 'side', day: mar(20)),
      });
    });
  });

  test('many dive writes in a row are one tick', () async {
    var ticks = 0;
    final watch = repository.watchDiveCourseChanges().listen((_) => ticks++);
    addTearDown(watch.cancel);
    for (var day = 1; day < 6; day++) {
      await insertDive('d$day', day, courses: ['rescue']);
    }
    await Future<void>.delayed(const Duration(milliseconds: 500));

    expect(ticks, 1);
  });

  group('a database that fails is reported, never read as no courses', () {
    final failure = throwsA(
      predicate((e) => '$e'.contains('no such table'), 'no such table'),
    );

    test('by the dive reads', () async {
      await db.customStatement('ALTER TABLE dives RENAME TO dives_gone');

      await expectLater(
        repository.diveDaysForTrip('trip', diverId: 'ana'),
        failure,
      );
      await expectLater(repository.diveDaysForCourse('rescue'), failure);
      await expectLater(repository.diveSpanForTrip('trip'), failure);
    });

    test('by a save', () async {
      await db.customStatement('DROP TABLE trip_courses');

      await expectLater(
        repository.applyChanges(const [], [link('rescue')]),
        failure,
      );
    });
  });

  test("deleting the trip tombstones every diver's links", () async {
    await repository.applyChanges(const [], [
      link('rescue'),
      link('bens'),
      link('deep', tripId: 'side'),
    ]);

    await TripRepository().deleteTrip('trip');

    expect(await tombstones(), unorderedEquals([idOf('rescue'), idOf('bens')]));
    expect(await repository.getById(idOf('deep', tripId: 'side')), isNotNull);
  });

  test('deleting the course tombstones its links', () async {
    await repository.applyChanges(const [], [link('rescue'), link('deep')]);

    await CourseRepository().deleteCourse('rescue');

    expect(await tombstones(), [idOf('rescue')]);
    expect((await stored()).single.courseId, 'deep');
  });
}
