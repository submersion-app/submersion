import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_times_sql.dart';
import 'package:submersion/features/trips/data/side_trip_sql.dart';
import 'package:submersion/features/trips/domain/entities/trip_course.dart';
import 'package:submersion/features/trips/domain/entities/trip_course_link.dart';
import 'package:submersion/features/trips/domain/services/trip_course_days.dart';
import 'package:submersion/features/trips/domain/services/trip_dive_days.dart';

/// The sync entity of `trip_courses`.
const tripCourseEntity = 'tripCourses';

/// The courses a diver takes on a trip (issue #5913), and the dives that put
/// a course on a trip by themselves.
///
/// A course is one diver's, so a trip shared between profiles holds links of
/// each: the reads of a trip name the diver whose courses they are for.
class TripCourseRepository {
  AppDatabase get _db => DatabaseService.instance.database;
  final SyncRepository _syncRepository = SyncRepository();
  final _log = LoggerService.forClass(TripCourseRepository);

  /// Emits whenever a link changes, a sync's writes among them.
  Stream<void> watchChanges() =>
      _db.tableUpdates(TableUpdateQuery.onTable(_db.tripCourses));

  /// Emits whenever the dive days of a course on a trip may have changed: a
  /// dive, its courses, or which trips are side trips.
  Stream<void> watchDiveCourseChanges() => _db.tableUpdates(
    TableUpdateQuery.allOf([
      TableUpdateQuery.onTable(_db.dives),
      TableUpdateQuery.onTable(_db.diveCourses),
      TableUpdateQuery.onTable(_db.trips),
    ]),
  );

  /// Link [id], or null when there is none.
  Future<TripCourseLink?> getById(String id) async {
    final row = await (_db.select(
      _db.tripCourses,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    return row == null ? null : _fromRow(row);
  }

  /// [diverId]'s courses on [tripId] itself, in the order they were added.
  Future<List<TripCourseLink>> getByTripId(
    String tripId, {
    required String diverId,
  }) => _links(
    'l.trip_id = ?1 AND l.course_id IN '
    '(SELECT id FROM courses WHERE diver_id = ?2)',
    [tripId, diverId],
  );

  /// [diverId]'s courses on [tripId] and on its side trips.
  Future<List<TripCourseLink>> getWithSideTrips(
    String tripId, {
    required String diverId,
  }) => _links(
    '(l.trip_id = ?1 OR l.trip_id IN (${sideTripIdsSql('?1')})) '
    'AND l.course_id IN (SELECT id FROM courses WHERE diver_id = ?2)',
    [tripId, diverId],
  );

  /// The trips [courseId] was put on.
  Future<List<TripCourseLink>> getByCourseId(String courseId) =>
      _links('l.course_id = ?1', [courseId]);

  /// The days [diverId] logged a dive for a course on [tripId] or one of its
  /// side trips, each once per course and trip. A plan nobody dived counts
  /// for nothing.
  Future<List<CourseDiveDay>> diveDaysForTrip(
    String tripId, {
    required String diverId,
  }) => _diveDays("${tripDivesScopeSql('d', '?1')} AND c.diver_id = ?2", [
    tripId,
    diverId,
  ]);

  /// The days a dive was logged for [courseId], on every trip that has one.
  Future<List<CourseDiveDay>> diveDaysForCourse(String courseId) =>
      _diveDays('c.id = ?1 AND d.trip_id IS NOT NULL', [courseId]);

  /// Writes [current] over [loaded], as a trip's or a course's sitting saves
  /// its links: those missing from [current] are deleted, those with other
  /// days updated and new ones added, keeping their ids. Answers whether any
  /// row changed.
  ///
  /// What another device did meanwhile stands: a course already put on the
  /// trip there takes the new link's days rather than a second row, and a
  /// link, course or trip deleted there stays deleted.
  Future<bool> applyChanges(
    List<TripCourseLink> loaded,
    List<TripCourseLink> current,
  ) async {
    try {
      final wrote = await _db.transaction(() => _apply(loaded, current));
      if (wrote) SyncEventBus.notifyLocalChange();
      return wrote;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to save trip courses',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  Future<bool> _apply(
    List<TripCourseLink> loaded,
    List<TripCourseLink> current,
  ) async {
    final before = {for (final l in loaded) l.id: l};
    final after = {for (final l in current) l.id};
    final removed = [
      for (final l in loaded)
        if (!after.contains(l.id)) l.id,
    ];
    final now = DateTime.now().millisecondsSinceEpoch;
    var wrote = removed.isNotEmpty;
    // Removals first: a course taken off and put back in one save frees its
    // pair before the new link claims it.
    if (removed.isNotEmpty) await _delete((t) => t.id.isIn(removed));
    for (final link in current) {
      final was = before[link.id];
      if (was == null) {
        wrote = await _add(link, now) || wrote;
      } else if (encodeCourseDays(was.days) != encodeCourseDays(link.days)) {
        wrote = await _setDays(link.id, link.days, now) || wrote;
      }
    }
    return wrote;
  }

  Future<bool> _add(TripCourseLink link, int now) async {
    final stored =
        await (_db.select(_db.tripCourses)..where(
              (t) =>
                  t.tripId.equals(link.tripId) &
                  t.courseId.equals(link.courseId),
            ))
            .getSingleOrNull();
    if (stored != null) {
      final days = decodeCourseDays(stored.days);
      final joined = normalizedCourseDays([...days, ...link.days]);
      if (joined.length == days.length) return false;
      return _setDays(stored.id, joined, now);
    }
    final trip = await (_db.select(
      _db.trips,
    )..where((t) => t.id.equals(link.tripId))).getSingleOrNull();
    final course = await (_db.select(
      _db.courses,
    )..where((c) => c.id.equals(link.courseId))).getSingleOrNull();
    if (trip == null || course == null) return false;
    await _db
        .into(_db.tripCourses)
        .insert(
          TripCoursesCompanion.insert(
            id: link.id,
            tripId: link.tripId,
            courseId: link.courseId,
            days: Value(encodeCourseDays(link.days)),
            createdAt: link.createdAt.millisecondsSinceEpoch,
            updatedAt: now,
          ),
        );
    await _markPending(link.id, now);
    return true;
  }

  Future<bool> _setDays(String id, List<DateTime> days, int now) async {
    final changed =
        await (_db.update(
          _db.tripCourses,
        )..where((t) => t.id.equals(id))).write(
          TripCoursesCompanion(
            days: Value(encodeCourseDays(days)),
            updatedAt: Value(now),
          ),
        );
    if (changed == 0) return false;
    await _markPending(id, now);
    return true;
  }

  /// Deletes every diver's links on [tripId], tombstoned. For deleting the
  /// trip, whose cascade would log nothing.
  Future<void> deleteByTripId(String tripId) =>
      _delete((t) => t.tripId.equals(tripId));

  /// Deletes the links of [courseId], tombstoned, before the course goes.
  Future<void> deleteByCourseId(String courseId) =>
      _delete((t) => t.courseId.equals(courseId));

  Future<void> _delete(
    Expression<bool> Function($TripCoursesTable t) where,
  ) async {
    final rows = await (_db.select(_db.tripCourses)..where(where)).get();
    if (rows.isEmpty) return;
    await (_db.delete(_db.tripCourses)..where(where)).go();
    await _syncRepository.logDeletions(
      entityType: tripCourseEntity,
      recordIds: [for (final r in rows) r.id],
    );
  }

  Future<void> _markPending(String id, int now) =>
      _syncRepository.markRecordPending(
        entityType: tripCourseEntity,
        recordId: id,
        localUpdatedAt: now,
      );

  Future<List<TripCourseLink>> _links(
    String where,
    List<String> arguments,
  ) async {
    try {
      final rows = await _db
          .customSelect(
            'SELECT l.* FROM trip_courses l WHERE $where '
            'ORDER BY l.created_at, l.id',
            variables: arguments.map(Variable.withString).toList(),
            readsFrom: {_db.tripCourses, _db.courses, _db.trips},
          )
          .get();
      return [for (final r in rows) _fromRow(_db.tripCourses.map(r.data))];
    } catch (e, stackTrace) {
      _log.error(
        'Failed to read trip courses',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The second arm is a representative-only link from an older app version
  /// (issue #2515): the column names a course only while the dive has no rows
  /// of its own.
  // stats-scope-exempt: course credit is deliberate, not descriptive
  Future<List<CourseDiveDay>> _diveDays(
    String where,
    List<String> arguments,
  ) async {
    try {
      final start = diveStartMillisSql('d');
      final undived = diveUndivedSql('d');
      final rows = await _db
          .customSelect(
            'SELECT c.id AS course_id, d.trip_id, $start AS started '
            'FROM dives d JOIN dive_courses dc ON dc.dive_id = d.id '
            'JOIN courses c ON c.id = dc.course_id '
            'WHERE $where AND NOT $undived '
            'UNION '
            'SELECT c.id AS course_id, d.trip_id, $start AS started '
            'FROM dives d JOIN courses c ON c.id = d.course_id '
            'WHERE $where AND NOT $undived AND NOT EXISTS '
            '(SELECT 1 FROM dive_courses x WHERE x.dive_id = d.id)',
            variables: arguments.map(Variable.withString).toList(),
            readsFrom: {_db.dives, _db.diveCourses, _db.courses, _db.trips},
          )
          .get();
      return {
        for (final r in rows)
          (
            courseId: r.read<String>('course_id'),
            tripId: r.read<String>('trip_id'),
            // A dive's times are its wall clock, stored as UTC.
            day: tripDay(
              DateTime.fromMillisecondsSinceEpoch(
                r.read<int>('started'),
                isUtc: true,
              ),
            ),
          ),
      }.toList();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to read the dive days of trip courses',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  TripCourseLink _fromRow(TripCourseRow row) => TripCourseLink(
    id: row.id,
    tripId: row.tripId,
    courseId: row.courseId,
    days: decodeCourseDays(row.days),
    createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt),
  );
}
