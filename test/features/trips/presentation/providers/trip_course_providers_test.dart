import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart' as domain;
import 'package:submersion/features/trips/domain/entities/trip_course.dart';
import 'package:submersion/features/trips/domain/entities/trip_course_link.dart';
import 'package:submersion/features/trips/presentation/providers/trip_course_providers.dart';
import 'package:submersion/features/trips/presentation/providers/trip_providers.dart';

import '../../../../helpers/test_database.dart';

/// The courses of a trip and the trips of a course (issue #5913), for the
/// active diver.
void main() {
  late AppDatabase db;
  late ProviderContainer container;
  final t0 = DateTime(2026, 12, 1);
  DateTime mar(int day) => DateTime(2027, 3, day);

  Future<void> trip(String id, {int? start, String? parent, String? diver}) =>
      db
          .into(db.trips)
          .insert(
            TripsCompanion.insert(
              id: id,
              name: id,
              diverId: Value(diver ?? 'ana'),
              startDate: Value(
                start == null ? null : mar(start).millisecondsSinceEpoch,
              ),
              endDate: Value(
                start == null ? null : mar(start + 7).millisecondsSinceEpoch,
              ),
              parentTripId: Value(parent),
              createdAt: 1,
              updatedAt: 1,
            ),
          );

  Future<void> dive(String id, int day, {String? tripId, String? course}) {
    final at = DateTime.utc(2027, 3, day, 9).millisecondsSinceEpoch;
    return db.transaction(() async {
      await db
          .into(db.dives)
          .insert(
            DivesCompanion.insert(
              id: id,
              diverId: const Value('ana'),
              tripId: Value(tripId),
              diveDateTime: at,
              entryTime: Value(at),
              createdAt: 0,
              updatedAt: 0,
            ),
          );
      if (course == null) return;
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
    });
  }

  Future<void> link(
    String tripId, {
    String course = 'rescue',
    List<DateTime> days = const [],
  }) => container.read(tripCourseRepositoryProvider).applyChanges(const [], [
    TripCourseLink(
      id: '$tripId-$course',
      tripId: tripId,
      courseId: course,
      days: days,
      createdAt: t0,
      updatedAt: t0,
    ),
  ]);

  /// Waits until [done] holds of what [provider] answers after a table tick.
  Future<T> settled<T>(FutureProvider<T> provider, bool Function(T) done) =>
      _settled(() => container.read(provider.future), done);

  Future<List<TripCourse>> courses(bool Function(List<TripCourse>) done) =>
      settled(tripCoursesProvider('red'), done);

  Future<List<CourseTrip>> trips(bool Function(List<CourseTrip>) done) =>
      settled(courseTripsProvider('rescue'), done);

  setUp(() async {
    db = await setUpTestDatabase();
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        validatedCurrentDiverIdProvider.overrideWith((ref) async => 'ana'),
      ],
    );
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
    await db
        .into(db.courses)
        .insert(
          CoursesCompanion.insert(
            id: 'rescue',
            diverId: 'ana',
            name: 'Rescue',
            agency: 'padi',
            startDate: 0,
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    await trip('red', start: 12);
  });
  tearDown(() async {
    container.dispose();
    await tearDownTestDatabase();
  });

  group('tripCoursesProvider re-reads', () {
    setUp(() async {
      container.listen(tripCoursesProvider('red'), (_, _) {});
      expect(await courses((c) => c.isEmpty), isEmpty);
    });

    test('when a course is put on the trip, and when it is renamed', () async {
      await link('red', days: [mar(13)]);
      final added = await courses((c) => c.isNotEmpty);
      expect(added.single.days, {mar(13)});

      await db
          .update(db.courses)
          .write(const CoursesCompanion(name: Value('Rescue Diver')));
      final renamed = await courses(
        (c) => c.single.course.name == 'Rescue Diver',
      );
      expect(renamed.single.course.name, 'Rescue Diver');
    });

    test('when a dive is given the course, and when it leaves', () async {
      await dive('d1', 14, tripId: 'red', course: 'rescue');
      final dived = await courses((c) => c.isNotEmpty);
      expect(dived.single.fromDivesOnly, isTrue);
      expect(dived.single.diveDays, {mar(14)});

      await db
          .update(db.dives)
          .write(const DivesCompanion(tripId: Value(null)));
      expect(await courses((c) => c.isEmpty), isEmpty);
    });
  });

  test('tripCoursesProvider answers none without an active diver', () async {
    await link('red');
    final anyone = ProviderContainer(
      overrides: [
        validatedCurrentDiverIdProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(anyone.dispose);
    expect(await anyone.read(tripCoursesProvider('red').future), isEmpty);
  });

  group('courseTripsProvider', () {
    test('lists linked and dived trips once, newest first, undated on '
        'top', () async {
      await trip('later', start: 20);
      await trip('someday');
      await link('red', days: [mar(13)]);
      await link('someday');
      await dive('d1', 14, tripId: 'red', course: 'rescue');
      await dive('d2', 21, tripId: 'later', course: 'rescue');

      final found = await trips((t) => t.length == 3);

      expect(found.map((t) => t.trip.id), ['someday', 'later', 'red']);
      expect(found[0].days, isEmpty);
      expect(found[1].link, isNull);
      expect(found[2].link!.id, 'red-rescue');
      expect(found[2].days, {mar(13), mar(14)});
    });

    test('names the side trip, not its larger trip', () async {
      await trip('side', start: 13, parent: 'red');
      await dive('d1', 14, tripId: 'side', course: 'rescue');

      final found = await trips((t) => t.isNotEmpty);

      expect(found.map((t) => t.trip.id), ['side']);
    });

    test('trips that start together, or have no dates, go by name', () {
      domain.Trip named(String id, String name, [DateTime? start]) =>
          domain.Trip(
            id: id,
            name: name,
            startDate: start,
            endDate: start,
            createdAt: t0,
            updatedAt: t0,
          );
      final shown = [
        named('c', 'Bonaire', mar(12)),
        named('b', 'aruba', mar(12)),
        named('e', 'Malta'),
        named('d', 'Malta'),
      ];

      final found = courseTripsOf(
        trips: shown,
        links: const [],
        dives: [
          for (final t in shown)
            (courseId: 'rescue', tripId: t.id, day: mar(12)),
        ],
      );

      expect(found.map((t) => t.trip.id), ['d', 'e', 'b', 'c']);
    });

    test('leaves out a trip the diver cannot see', () async {
      await trip('hers', start: 12, diver: 'ben');
      await link('hers');
      await link('red');

      final found = await trips((t) => t.isNotEmpty);

      expect(found.map((t) => t.trip.id), ['red']);
    });
  });

  test('tripDaySpanProvider covers the dates and any dive outside', () async {
    await dive('d1', 22, tripId: 'red');
    expect(await container.read(tripDaySpanProvider('red').future), (
      start: mar(12),
      end: mar(22),
    ));
    expect(
      container.exists(divesForTripProvider('red')),
      isFalse,
      reason: 'days are numbered without loading the dives',
    );
    await trip('someday');
    expect(await container.read(tripDaySpanProvider('someday').future), isNull);
  });
}

Future<T> _settled<T>(Future<T> Function() read, bool Function(T) done) async {
  var value = await read();
  for (var i = 0; i < 40 && !done(value); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 25));
    value = await read();
  }
  return value;
}
