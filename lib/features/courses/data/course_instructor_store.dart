import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/courses/domain/entities/course_instructor.dart';

/// The rows of course_instructors (issue #5728): read for many courses at
/// once, and written as a course's whole list, diffed against what is
/// stored so an unchanged entry keeps its clock.
class CourseInstructorStore {
  CourseInstructorStore(this._db, this._sync);

  final AppDatabase _db;
  final SyncRepository _sync;

  /// Each course's entries, by course id, ordered by position then age. A
  /// course with none is absent.
  Future<Map<String, List<CourseInstructor>>> forCourses(
    Iterable<String> courseIds,
  ) async {
    final ids = courseIds.toSet();
    if (ids.isEmpty) return const {};
    final rows =
        await (_db.select(_db.courseInstructors)
              ..where((t) => t.courseId.isIn(ids))
              ..orderBy([
                (t) => OrderingTerm.asc(t.sortOrder),
                (t) => OrderingTerm.asc(t.createdAt),
              ]))
            .get();
    final byCourse = <String, List<CourseInstructor>>{};
    for (final row in rows) {
      (byCourse[row.courseId] ??= []).add(_toEntry(row));
    }
    return byCourse;
  }

  /// Makes [courseId]'s stored entries [wanted], in that order: updates an
  /// entry whose id is stored and whose values changed, inserts a new one,
  /// deletes and tombstones one no longer wanted. Only inserted and changed
  /// entries are marked pending. Blank entries are dropped.
  Future<void> write(
    String courseId,
    List<CourseInstructor> wanted, {
    required int now,
  }) async {
    final stored = {
      for (final row in await (_db.select(
        _db.courseInstructors,
      )..where((t) => t.courseId.equals(courseId))).get())
        row.id: row,
    };
    final kept = [
      for (final e in wanted)
        if (!e.isBlank) e,
    ];
    final keptIds = {for (final e in kept) e.id};

    for (final id in stored.keys) {
      if (keptIds.contains(id)) continue;
      await (_db.delete(
        _db.courseInstructors,
      )..where((t) => t.id.equals(id))).go();
      await _sync.logDeletion(entityType: 'courseInstructors', recordId: id);
    }

    for (var i = 0; i < kept.length; i++) {
      final e = kept[i];
      final name = _textOrNull(e.name);
      final number = _textOrNull(e.number);
      final old = stored[e.id];
      if (old == null) {
        await _db
            .into(_db.courseInstructors)
            .insert(
              CourseInstructorsCompanion.insert(
                id: e.id,
                courseId: courseId,
                buddyId: Value(e.buddyId),
                name: Value(name),
                number: Value(number),
                role: Value(e.role.name),
                sortOrder: Value(i),
                createdAt: now,
                updatedAt: now,
              ),
            );
        await _sync.markRecordPending(
          entityType: 'courseInstructors',
          recordId: e.id,
          localUpdatedAt: now,
        );
      } else if (old.buddyId != e.buddyId ||
          old.name != name ||
          old.number != number ||
          old.role != e.role.name ||
          old.sortOrder != i) {
        await (_db.update(
          _db.courseInstructors,
        )..where((t) => t.id.equals(e.id))).write(
          CourseInstructorsCompanion(
            buddyId: Value(e.buddyId),
            name: Value(name),
            number: Value(number),
            role: Value(e.role.name),
            sortOrder: Value(i),
            updatedAt: Value(now),
          ),
        );
        await _sync.markRecordPending(
          entityType: 'courseInstructors',
          recordId: e.id,
          localUpdatedAt: now,
        );
      }
    }
  }

  /// Tombstones [courseId]'s entries, for a course being deleted: the FK
  /// cascade removes the rows, but peers need a tombstone per row.
  Future<void> deleteAllFor(String courseId) async {
    final rows = await (_db.select(
      _db.courseInstructors,
    )..where((t) => t.courseId.equals(courseId))).get();
    await (_db.delete(
      _db.courseInstructors,
    )..where((t) => t.courseId.equals(courseId))).go();
    for (final row in rows) {
      await _sync.logDeletion(
        entityType: 'courseInstructors',
        recordId: row.id,
      );
    }
  }

  static String? _textOrNull(String? text) {
    final trimmed = text?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  static CourseInstructor _toEntry(CourseInstructorRow row) => CourseInstructor(
    id: row.id,
    courseId: row.courseId,
    buddyId: row.buddyId,
    name: row.name,
    number: row.number,
    role: CourseInstructorRole.fromSlug(row.role),
    sortOrder: row.sortOrder,
    createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(row.updatedAt),
  );
}
