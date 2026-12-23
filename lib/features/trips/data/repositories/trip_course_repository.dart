import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/core/utils/stream_debounce.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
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
  /// Debounced like the dive ticks, so an import or a sync reads them once.
  Stream<void> watchDiveCourseChanges() => _db
      .tableUpdates(
        TableUpdateQuery.allOf([
          TableUpdateQuery.onTable(_db.dives),
          TableUpdateQuery.onTable(_db.diveCourses),
          TableUpdateQuery.onTable(_db.trips),
        ]),
      )
      .debounce(DiveRepository.changeTickDebounce);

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

  /// The first and last day [diverId] has a dive on [tripId] or its side
  /// trips, plans included, as the trip's pages count its days. Null without
  /// any.
  Future<DaySpan?> diveSpanForTrip(String tripId, {String? diverId}) async {
    try {
      final start = diveStartMillisSql('d');
      final row = await _db
          .customSelect(
            // stats-scope-exempt: the days the trip shows, not a statistic
            'SELECT MIN($start) AS first, MAX($start) AS last FROM dives d '
            "WHERE ${tripDivesScopeSql('d', '?1')}"
            "${diverId == null ? '' : ' AND d.diver_id = ?2'}",
            variables: [
              Variable.withString(tripId),
              if (diverId != null) Variable.withString(diverId),
            ],
            readsFrom: {_db.dives, _db.trips},
          )
          .getSingle();
      final first = row.readNullable<int>('first');
      final last = row.readNullable<int>('last');
      if (first == null || last == null) return null;
      return (start: _wallClockDay(first), end: _wallClockDay(last));
    } catch (e, stackTrace) {
      _log.error(
        'Failed to read the dive span of trip: $tripId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Writes [current] over [loaded], as a trip's or a course's sitting saves
  /// its links: those missing from [current] are deleted, those with other
  /// days updated and new ones added, keeping their ids. Answers whether any
  /// row changed.
  ///
  /// What another device did meanwhile stands: a course already put on the
  /// trip there takes the new link's days rather than a second row, days added
  /// or taken off there stay so, and a link, course or trip deleted there
  /// stays deleted. A link found under another id, as a sync leaves it when
  /// two devices made the same one, is still the link meant here.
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
    final removed = <String>[];
    for (final l in loaded) {
      if (after.contains(l.id)) continue;
      final stored = await _stored(l);
      if (stored != null) removed.add(stored.id);
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    var wrote = removed.isNotEmpty;
    // Removals first: a course taken off and put back in one save frees its
    // pair before the new link claims it.
    if (removed.isNotEmpty) await _delete((t) => t.id.isIn(removed));
    for (final link in current) {
      final was = before[link.id];
      wrote =
          await (was == null
              ? _add(link, now)
              : _changeDays(was.days, link, now)) ||
          wrote;
    }
    return wrote;
  }

  /// The row of [link]: by its id, else by its trip and course.
  Future<TripCourseRow?> _stored(TripCourseLink link) async =>
      await (_db.select(
        _db.tripCourses,
      )..where((t) => t.id.equals(link.id))).getSingleOrNull() ??
      await (_db.select(_db.tripCourses)..where(
            (t) =>
                t.tripId.equals(link.tripId) & t.courseId.equals(link.courseId),
          ))
          .getSingleOrNull();

  /// Takes the days off that [link] no longer has of [was], and adds its new
  /// ones; the row's others stay.
  Future<bool> _changeDays(
    List<DateTime> was,
    TripCourseLink link,
    int now,
  ) async {
    final removed = was.toSet().difference(link.days.toSet());
    final added = link.days.toSet().difference(was.toSet());
    if (removed.isEmpty && added.isEmpty) return false;
    final stored = await _stored(link);
    if (stored == null) return false;
    return _setDays(stored, [
      for (final day in decodeCourseDays(stored.days))
        if (!removed.contains(day)) day,
      ...added,
    ], now);
  }

  Future<bool> _add(TripCourseLink link, int now) async {
    final stored = await _stored(link);
    if (stored != null) {
      return _setDays(stored, [
        ...decodeCourseDays(stored.days),
        ...link.days,
      ], now);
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

  /// Writes [days] to [row], unless it has them already.
  Future<bool> _setDays(TripCourseRow row, List<DateTime> days, int now) async {
    final value = encodeCourseDays(normalizedCourseDays(days));
    if (value == encodeCourseDays(decodeCourseDays(row.days))) return false;
    await (_db.update(_db.tripCourses)..where((t) => t.id.equals(row.id)))
        .write(TripCoursesCompanion(days: Value(value), updatedAt: Value(now)));
    await _markPending(row.id, now);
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
            day: _wallClockDay(r.read<int>('started')),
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

  /// The calendar day of a dive's time, which is its wall clock stored as UTC.
  DateTime _wallClockDay(int millis) =>
      tripDay(DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true));

  TripCourseLink _fromRow(TripCourseRow row) => TripCourseLink(
    id: row.id,
    tripId: row.tripId,
    courseId: row.courseId,
    days: decodeCourseDays(row.days),
    createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt),
  );
}
