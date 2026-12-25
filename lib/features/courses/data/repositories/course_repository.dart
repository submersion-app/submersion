import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/core/text/fuzzy_match.dart' show foldForSearch;
import 'package:submersion/features/courses/data/course_certification_links.dart';
import 'package:submersion/features/courses/data/course_instructor_store.dart';
import 'package:submersion/features/courses/data/dive_course_links.dart';
import 'package:submersion/features/courses/domain/course_instructor_ids.dart';
import 'package:submersion/features/courses/domain/entities/course.dart'
    as domain;
import 'package:submersion/features/courses/domain/entities/course_instructor.dart';
import 'package:submersion/features/documents/data/repositories/document_repository.dart';
import 'package:submersion/features/documents/domain/entities/document.dart';
import 'package:submersion/features/trips/data/repositories/trip_course_repository.dart';

class CourseRepository {
  AppDatabase get _db => DatabaseService.instance.database;
  final SyncRepository _syncRepository = SyncRepository();
  final _uuid = const Uuid();
  final _log = LoggerService.forClass(CourseRepository);

  /// A dive's courses (issue #2515).
  DiveCourseLinks get _diveLinks => DiveCourseLinks(_db, _syncRepository);

  /// A course's certifications (issue #2515).
  CourseCertificationLinks get _certLinks =>
      CourseCertificationLinks(_db, _syncRepository);

  /// A course's instructors (issue #5728).
  CourseInstructorStore get _instructors =>
      CourseInstructorStore(_db, _syncRepository);

  /// Not dated yet: neither a start nor a completion. The lists put these
  /// first, and sort a completed course with no start by its completion, as
  /// compareCoursesByDate does (issue #5677).
  static Expression<bool> _undated($CoursesTable t) =>
      t.startDate.isNull() & t.completionDate.isNull();

  /// [courses] with their instructors, read in one query: the stored
  /// entries, or a course's single legacy instructor when it has none.
  Future<List<domain.Course>> _withInstructors(
    List<domain.Course> courses,
  ) async {
    if (courses.isEmpty) return courses;
    final stored = await _instructors.forCourses(courses.map((c) => c.id));
    return [
      for (final c in courses)
        courseWithInstructors(c, stored[c.id] ?? const []),
    ];
  }

  Future<domain.Course?> _oneWithInstructors(domain.Course? course) async =>
      course == null ? null : (await _withInstructors([course])).single;

  /// Get all courses ordered by start date (newest first)
  ///
  /// [ids] narrows the read to those records (Global Search's few rows,
  /// issue #4247), on the same terms.
  Future<List<domain.Course>> getAllCourses({
    String? diverId,
    List<String>? ids,
  }) async {
    if (ids != null && ids.isEmpty) return const [];
    try {
      final query = _db.select(_db.courses)
        ..orderBy([
          (t) => OrderingTerm.desc(_undated(t)),
          (t) => OrderingTerm.desc(coalesce([t.startDate, t.completionDate])),
          (t) => OrderingTerm.asc(t.name),
        ]);
      if (ids != null) query.where((t) => t.id.isIn(ids));

      if (diverId != null) {
        query.where((t) => t.diverId.equals(diverId));
      }

      final rows = await query.get();
      return await _withInstructors(rows.map(_mapRowToCourse).toList());
    } catch (e, stackTrace) {
      _log.error('Failed to get all courses', error: e, stackTrace: stackTrace);
      rethrow;
    }
  }

  /// Emits whenever the `courses` table changes so list providers can
  /// refresh after a sync or any other write.
  Stream<void> watchCoursesChanges() => _db.tableUpdates(
    TableUpdateQuery.allOf([
      TableUpdateQuery.onTable(_db.courses),
      // A sync can change only a course's instructors (issue #5728).
      TableUpdateQuery.onTable(_db.courseInstructors),
    ]),
  );

  /// Emits whenever a dive-to-course or course-to-certification link may have
  /// changed (issue #2515), including through a sync apply.
  Stream<void> watchCourseLinkChanges() => _db.tableUpdates(
    TableUpdateQuery.allOf([
      TableUpdateQuery.onTable(_db.dives),
      TableUpdateQuery.onTable(_db.diveCourses),
      TableUpdateQuery.onTable(_db.certifications),
    ]),
  );

  /// Get course by ID
  Future<domain.Course?> getCourseById(String id) async {
    try {
      final query = _db.select(_db.courses)..where((t) => t.id.equals(id));

      final row = await query.getSingleOrNull();
      return await _oneWithInstructors(
        row == null ? null : _mapRowToCourse(row),
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get course by id: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get courses for a specific diver
  Future<List<domain.Course>> getCoursesForDiver(String diverId) async {
    return getAllCourses(diverId: diverId);
  }

  /// Get in-progress courses (completionDate is null)
  Future<List<domain.Course>> getInProgressCourses({String? diverId}) async {
    try {
      final query = _db.select(_db.courses)
        ..where((t) => t.completionDate.isNull())
        ..orderBy([
          (t) => OrderingTerm.desc(_undated(t)),
          (t) => OrderingTerm.desc(coalesce([t.startDate, t.completionDate])),
        ]);

      if (diverId != null) {
        query.where((t) => t.diverId.equals(diverId));
      }

      final rows = await query.get();
      return await _withInstructors(rows.map(_mapRowToCourse).toList());
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get in-progress courses',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get completed courses (completionDate is not null)
  Future<List<domain.Course>> getCompletedCourses({String? diverId}) async {
    try {
      final query = _db.select(_db.courses)
        ..where((t) => t.completionDate.isNotNull())
        ..orderBy([(t) => OrderingTerm.desc(t.completionDate)]);

      if (diverId != null) {
        query.where((t) => t.diverId.equals(diverId));
      }

      final rows = await query.get();
      return await _withInstructors(rows.map(_mapRowToCourse).toList());
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get completed courses',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get courses by agency
  Future<List<domain.Course>> getCoursesByAgency(
    String agencyId, {
    String? diverId,
  }) async {
    try {
      final query = _db.select(_db.courses)
        ..where((t) => t.agency.equals(agencyId))
        ..orderBy([
          (t) => OrderingTerm.desc(_undated(t)),
          (t) => OrderingTerm.desc(coalesce([t.startDate, t.completionDate])),
        ]);

      if (diverId != null) {
        query.where((t) => t.diverId.equals(diverId));
      }

      final rows = await query.get();
      return await _withInstructors(rows.map(_mapRowToCourse).toList());
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get courses by agency: $agencyId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// A dive's courses, the representative (`dives.course_id`) first, then the
  /// earliest first, as [DiveCourseLinks] orders them (issue #2515).
  // stats-scope-exempt: course credit is deliberate, not descriptive
  Future<List<domain.Course>> getCoursesForDive(String diveId) async {
    try {
      final results = await _db
          .customSelect(
            '''
        SELECT * FROM (
          SELECT c.* FROM dive_courses dc
          JOIN courses c ON c.id = dc.course_id
          WHERE dc.dive_id = ?1
          UNION
          SELECT c.* FROM dives d
          JOIN courses c ON c.id = d.course_id
          WHERE d.id = ?1
            AND NOT EXISTS (
              SELECT 1 FROM dive_courses x WHERE x.dive_id = d.id
            )
        ) u
        ORDER BY (u.id IS (SELECT course_id FROM dives WHERE id = ?1)) DESC,
          ${DiveCourseLinks.earliestFirstSql('u')}
      ''',
            // The second arm is a representative-only link from an older app
            // version that the seed has not reached yet.
            variables: [Variable.withString(diveId)],
            readsFrom: {_db.diveCourses, _db.courses, _db.dives},
          )
          .get();
      return await _withInstructors(results.map(_mapQueryRowToCourse).toList());
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get courses for dive: $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get course for a specific certification
  Future<domain.Course?> getCourseForCertification(
    String certificationId,
  ) async {
    try {
      // The certification side is the truth since v288 (#2515);
      // courses.certification_id is only a representative.
      final results = await _db
          .customSelect(
            '''
        SELECT c.* FROM courses c
        INNER JOIN certifications cert ON cert.course_id = c.id
        WHERE cert.id = ?
      ''',
            variables: [Variable.withString(certificationId)],
          )
          .get();

      if (results.isEmpty) return null;
      return await _oneWithInstructors(_mapQueryRowToCourse(results.first));
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get course for certification: $certificationId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Get count of dives for a course
  /// Deliberately does NOT apply DiveStatsScope. The diver linked this dive
  /// to the course on purpose; excluding it from statistics is a statement
  /// about their logbook averages, not a retraction of course credit. Do not
  /// "fix" this.
  // stats-scope-exempt: course credit is deliberate, not descriptive
  Future<int> getDiveCountForCourse(String courseId) async {
    try {
      final result = await _db
          .customSelect(
            '''
        SELECT COUNT(*) as count FROM dive_courses
        WHERE course_id = ?
      ''',
            variables: [Variable.withString(courseId)],
          )
          .getSingle();

      return result.data['count'] as int;
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get dive count for course: $courseId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Search courses by name
  Future<List<domain.Course>> searchCourses(
    String query, {
    String? diverId,
  }) async {
    final searchTerm = '%${foldForSearch(query)}%';

    final diverFilter = diverId != null ? 'AND diver_id = ?' : '';
    final variables = [
      Variable.withString(searchTerm),
      Variable.withString(searchTerm),
      if (diverId != null) Variable.withString(diverId),
    ];

    final results = await _db.customSelect('''
      SELECT * FROM courses
      WHERE (search_fold(name) LIKE ?
         OR search_fold(location) LIKE ?)
      $diverFilter
      ORDER BY (start_date IS NULL AND completion_date IS NULL) DESC,
        COALESCE(start_date, completion_date) DESC, name ASC
    ''', variables: variables).get();

    return _withInstructors(results.map(_mapQueryRowToCourse).toList());
  }

  /// Create a new course
  Future<domain.Course> createCourse(domain.Course course) async {
    try {
      _log.info('Creating course: ${course.name}');
      final id = course.id.isEmpty ? _uuid.v4() : course.id;
      final now = DateTime.now();
      final lead = _representative(course);
      var instructors = course.instructors;

      await _db.transaction(() async {
        await _db
            .into(_db.courses)
            .insert(
              CoursesCompanion(
                id: Value(id),
                diverId: Value(course.diverId),
                name: Value(course.name),
                agency: Value(course.agency),
                startDate: Value(course.startDate?.millisecondsSinceEpoch),
                completionDate: Value(
                  course.completionDate?.millisecondsSinceEpoch,
                ),
                instructorId: Value(lead?.buddyId),
                instructorName: Value(_textOrNull(lead?.name)),
                instructorNumber: Value(_textOrNull(lead?.number)),
                // certification_id is derived; CourseCertificationLinks owns
                // it (#2515).
                location: Value(course.location),
                cost: Value(course.cost),
                costCurrency: Value(course.costCurrency),
                notes: Value(course.notes),
                createdAt: Value(now.millisecondsSinceEpoch),
                updatedAt: Value(now.millisecondsSinceEpoch),
              ),
            );

        await _syncRepository.markRecordPending(
          entityType: 'courses',
          recordId: id,
          localUpdatedAt: now.millisecondsSinceEpoch,
        );
        instructors = await _instructors.write(
          id,
          course.instructors,
          now: now.millisecondsSinceEpoch,
        );
      });
      SyncEventBus.notifyLocalChange();

      _log.info('Created course with id: $id');
      return course.copyWith(
        id: id,
        instructors: instructors,
        createdAt: now,
        updatedAt: now,
      );
    } catch (e, stackTrace) {
      _log.error(
        'Failed to create course: ${course.name}',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Update an existing course
  Future<void> updateCourse(domain.Course course) async {
    try {
      _log.info('Updating course: ${course.id}');
      final now = DateTime.now().millisecondsSinceEpoch;
      final lead = _representative(course);

      await _db.transaction(() async {
        final before = await (_db.select(
          _db.courses,
        )..where((t) => t.id.equals(course.id))).getSingleOrNull();
        final rowsAffected =
            await (_db.update(
              _db.courses,
            )..where((t) => t.id.equals(course.id))).write(
              CoursesCompanion(
                name: Value(course.name),
                agency: Value(course.agency),
                startDate: Value(course.startDate?.millisecondsSinceEpoch),
                completionDate: Value(
                  course.completionDate?.millisecondsSinceEpoch,
                ),
                instructorId: Value(lead?.buddyId),
                instructorName: Value(_textOrNull(lead?.name)),
                instructorNumber: Value(_textOrNull(lead?.number)),
                // certification_id is derived; CourseCertificationLinks owns
                // it (#2515).
                location: Value(course.location),
                cost: Value(course.cost),
                costCurrency: Value(course.costCurrency),
                notes: Value(course.notes),
                updatedAt: Value(now),
              ),
            );

        // A `where` clause that matches nothing is not an error to SQLite, so an
        // update against a missing (or empty) id would otherwise report success
        // while persisting nothing. Fail loudly instead of losing the edit.
        if (rowsAffected == 0) {
          throw StateError('No course found to update with id "${course.id}"');
        }

        await _syncRepository.markRecordPending(
          entityType: 'courses',
          recordId: course.id,
          localUpdatedAt: now,
        );
        await _instructors.write(
          course.id,
          course.instructors,
          now: now,
          hadLegacy:
              before?.instructorId != null ||
              before?.instructorName != null ||
              before?.instructorNumber != null,
        );
        // A dive's representative is its earliest course by date, then name,
        // so editing either can move it (#2515). Only a dive whose value
        // actually changes is stamped for sync.
        final links = await (_db.select(
          _db.diveCourses,
        )..where((t) => t.courseId.equals(course.id))).get();
        for (final link in links) {
          await _diveLinks.refreshRepresentative(
            link.diveId,
            now: now,
            markPending: true,
          );
        }
      });
      SyncEventBus.notifyLocalChange();
      _log.info('Updated course: ${course.id}');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to update course: ${course.id}',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Delete a course
  ///
  /// The FK clears, the course delete, and every tombstone are wrapped in a
  /// single transaction (TripRepository.deleteTrip pattern). The requirement
  /// and link children are removed by FK cascade the moment the course row is
  /// deleted, but sync needs per-row tombstones (issue #466) or peers
  /// resurrect them; a non-atomic delete that failed after the cascade but
  /// before the tombstones would leave the children permanently gone locally
  /// yet un-tombstoned, so a peer would re-send them.
  Future<void> deleteCourse(String id) => ChangeLogScope.bulk(
    DatabaseService.instance.databaseOrNull,
    label: ChangeLogLabels.deletedRecord,
    body: () => _deleteCourseInner(id),
  );

  Future<void> _deleteCourseInner(String id) async {
    try {
      _log.info('Deleting course: $id');

      await _db.transaction(() async {
        final now = DateTime.now().millisecondsSinceEpoch;
        // Its documents go with it, tombstoned (issue #2613).
        await DocumentRepository().deleteForOwner(DocumentOwnerKind.course, id);
        // The trips it was put on lose it, tombstoned (issue #5913).
        await TripCourseRepository().deleteByCourseId(id);

        // Its dive links go with it, tombstoned, and each affected dive's
        // representative moves to its next course (#2515). A dive that only
        // names the course in its representative column (an older app
        // version's link) is cleared the same way.
        final diveLinks = await (_db.select(
          _db.diveCourses,
        )..where((t) => t.courseId.equals(id))).get();
        final legacyDives = await (_db.select(
          _db.dives,
        )..where((t) => t.courseId.equals(id))).get();
        await (_db.delete(
          _db.diveCourses,
        )..where((t) => t.courseId.equals(id))).go();
        for (final link in diveLinks) {
          await _syncRepository.logDeletion(
            entityType: 'diveCourses',
            recordId: link.id,
          );
        }
        for (final diveId in {
          for (final l in diveLinks) l.diveId,
          for (final d in legacyDives) d.id,
        }) {
          await _diveLinks.refreshRepresentative(
            diveId,
            now: now,
            markPending: true,
          );
        }

        // Clear courseId from any linked certifications
        final certIds = [
          for (final c in await (_db.select(
            _db.certifications,
          )..where((t) => t.courseId.equals(id))).get())
            c.id,
        ];
        await _db.customStatement(
          'UPDATE certifications SET course_id = NULL, updated_at = ? '
          'WHERE course_id = ?',
          [now, id],
        );
        for (final certId in certIds) {
          await _syncRepository.markRecordPending(
            entityType: 'certifications',
            recordId: certId,
            localUpdatedAt: now,
          );
        }

        // A trip cost line that paid for it stays, without the course
        // (issue #5959).
        final costIds = [
          for (final c in await (_db.select(
            _db.tripCosts,
          )..where((t) => t.courseId.equals(id))).get())
            c.id,
        ];
        await (_db.update(
          _db.tripCosts,
        )..where((t) => t.courseId.equals(id))).write(
          TripCostsCompanion(
            courseId: const Value(null),
            updatedAt: Value(now),
          ),
        );
        for (final costId in costIds) {
          await _syncRepository.markRecordPending(
            entityType: 'tripCosts',
            recordId: costId,
            localUpdatedAt: now,
          );
        }

        // Collect requirement/link ids before the cascade removes the rows.
        final requirements = await (_db.select(
          _db.courseRequirements,
        )..where((t) => t.courseId.equals(id))).get();
        final requirementIds = requirements.map((r) => r.id).toList();
        final links = requirementIds.isEmpty
            ? <CourseRequirementDiveRow>[]
            : await (_db.select(
                _db.courseRequirementDives,
              )..where((t) => t.requirementId.isIn(requirementIds))).get();

        // Its instructors go with it, tombstoned (issue #5728).
        await _instructors.deleteAllFor(id);

        // Delete the course (FK cascade removes requirements and links)
        await (_db.delete(_db.courses)..where((t) => t.id.equals(id))).go();

        await _syncRepository.logDeletion(entityType: 'courses', recordId: id);
        for (final requirement in requirements) {
          await _syncRepository.logDeletion(
            entityType: 'courseRequirements',
            recordId: requirement.id,
          );
        }
        for (final link in links) {
          await _syncRepository.logDeletion(
            entityType: 'courseRequirementDives',
            recordId: link.id,
          );
        }
      });

      SyncEventBus.notifyLocalChange();
      _log.info('Deleted course: $id');
    } catch (e, stackTrace) {
      _log.error(
        'Failed to delete course: $id',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Adds [courseId] to [diveId]'s courses (#2515).
  Future<void> linkDiveToCourse(String diveId, String courseId) =>
      _changeDiveCourses(diveId, add: courseId);

  /// Removes [courseId] from [diveId]'s courses, keeping its others (#2515).
  Future<void> unlinkDiveFromCourse(String diveId, String courseId) =>
      _changeDiveCourses(diveId, remove: courseId);

  Future<void> _changeDiveCourses(
    String diveId, {
    String? add,
    String? remove,
  }) async {
    try {
      _log.info('Changing courses of dive $diveId: +$add -$remove');
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.transaction(() async {
        final current =
            (await _diveLinks.courseIdsForDives([diveId]))[diveId] ??
            const <String>[];
        await _diveLinks.writeCourseSet(diveId, [
          for (final c in current)
            if (c != remove) c,
          ?add,
        ], now: now);
        await (_db.update(_db.dives)..where((t) => t.id.equals(diveId))).write(
          DivesCompanion(updatedAt: Value(now)),
        );
        await _syncRepository.markRecordPending(
          entityType: 'dives',
          recordId: diveId,
          localUpdatedAt: now,
        );
      });
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to change the courses of dive $diveId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// Makes [courseId]'s earned certifications exactly [certificationIds]
  /// (#2515). A certification linked to another course moves here.
  Future<void> setCourseCertifications(
    String courseId,
    List<String> certificationIds,
  ) async {
    try {
      _log.info('Setting certifications of course $courseId');
      final now = DateTime.now().millisecondsSinceEpoch;
      await _db.transaction(
        () => _certLinks.setCourseCertifications(
          courseId,
          certificationIds,
          now: now,
        ),
      );
      SyncEventBus.notifyLocalChange();
    } catch (e, stackTrace) {
      _log.error(
        'Failed to set certifications of course $courseId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The entry the single-instructor columns copy: the first non-blank
  /// Instructor.
  static CourseInstructor? _representative(domain.Course course) =>
      courseInstructorRepresentative([
        for (final e in course.instructors)
          if (!e.isBlank) e,
      ]);

  static String? _textOrNull(String? text) {
    final trimmed = text?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  // Private mapping methods

  domain.Course _mapRowToCourse(Course row) {
    return domain.Course(
      id: row.id,
      diverId: row.diverId,
      name: row.name,
      agency: row.agency,
      startDate: _parseDateTime(row.startDate),
      completionDate: _parseDateTime(row.completionDate),
      instructorId: row.instructorId,
      instructorName: row.instructorName,
      instructorNumber: row.instructorNumber,
      certificationId: row.certificationId,
      location: row.location,
      cost: row.cost,
      costCurrency: row.costCurrency,
      notes: row.notes,
      createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt),
    );
  }

  domain.Course _mapQueryRowToCourse(QueryRow row) {
    return domain.Course(
      id: row.data['id'] as String,
      diverId: row.data['diver_id'] as String,
      name: row.data['name'] as String,
      agency: row.data['agency'] as String,
      startDate: _parseDateTime(row.data['start_date'] as int?),
      completionDate: _parseDateTime(row.data['completion_date'] as int?),
      instructorId: row.data['instructor_id'] as String?,
      instructorName: row.data['instructor_name'] as String?,
      instructorNumber: row.data['instructor_number'] as String?,
      certificationId: row.data['certification_id'] as String?,
      location: row.data['location'] as String?,
      cost: (row.data['cost'] as num?)?.toDouble(),
      costCurrency: row.data['cost_currency'] as String?,
      notes: (row.data['notes'] as String?) ?? '',
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        row.data['created_at'] as int,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        row.data['updated_at'] as int,
      ),
    );
  }

  DateTime? _parseDateTime(int? timestamp) {
    return timestamp != null
        ? DateTime.fromMillisecondsSinceEpoch(timestamp)
        : null;
  }
}
