import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/courses/domain/entities/course_instructor.dart';

/// What a buddy merge did to course instructors (issue #5728), so its undo
/// can put them back: the values it changed on each entry it kept, as they
/// were; the entries it removed because the same person was already on that
/// course; and each course's single-instructor columns, as they were.
class CourseInstructorMergeSnapshot {
  final Map<String, CourseInstructorsCompanion> entryOriginals;
  final List<CourseInstructorRow> removedEntries;
  final Map<String, CoursesCompanion> courseOriginals;

  const CourseInstructorMergeSnapshot({
    this.entryOriginals = const {},
    this.removedEntries = const [],
    this.courseOriginals = const {},
  });
}

/// Moves the course instructor entries naming [fromBuddyIds] to [toBuddyId]
/// for a buddy merge about to delete [fromBuddyIds], whose delete would
/// otherwise clear the links. Where the merged people now appear twice on
/// one course, the entry listed first stays, with its role, takes a name or
/// number it lacks from the others, and they are deleted and tombstoned.
/// Each course's single-instructor columns follow. Runs inside the caller's
/// transaction and does not notify.
Future<CourseInstructorMergeSnapshot> repointCourseInstructorsForMerge(
  AppDatabase db,
  SyncRepository syncRepository, {
  required List<String> fromBuddyIds,
  required String toBuddyId,
  required int now,
}) async {
  if (fromBuddyIds.isEmpty) return const CourseInstructorMergeSnapshot();

  final people = {...fromBuddyIds, toBuddyId};
  final rows =
      await (db.select(db.courseInstructors)
            ..where((t) => t.buddyId.isIn(people))
            ..orderBy([
              (t) => OrderingTerm.asc(t.courseId),
              (t) => OrderingTerm.asc(t.sortOrder),
              (t) => OrderingTerm.asc(t.createdAt),
            ]))
          .get();
  final touched = {
    for (final r in rows)
      if (fromBuddyIds.contains(r.buddyId)) r.courseId,
  };
  final byCourse = <String, List<CourseInstructorRow>>{};
  for (final row in rows) {
    if (touched.contains(row.courseId)) {
      (byCourse[row.courseId] ??= []).add(row);
    }
  }

  final originals = <String, CourseInstructorsCompanion>{};
  final removed = <CourseInstructorRow>[];
  for (final [kept, ...others] in byCourse.values) {
    for (final row in others) {
      await (db.delete(
        db.courseInstructors,
      )..where((t) => t.id.equals(row.id))).go();
      await syncRepository.logDeletion(
        entityType: 'courseInstructors',
        recordId: row.id,
      );
      removed.add(row);
    }
    // The only number or written name must not go with the entry it was on.
    final name = _written(kept.name, others.map((r) => r.name));
    final number = _written(kept.number, others.map((r) => r.number));
    if (kept.buddyId == toBuddyId &&
        kept.name == name &&
        kept.number == number) {
      continue;
    }
    originals[kept.id] = await _writeEntry(
      db,
      syncRepository,
      kept,
      CourseInstructorsCompanion(
        buddyId: Value(toBuddyId),
        name: Value(name),
        number: Value(number),
      ),
      now: now,
    );
  }

  final courseOriginals = <String, CoursesCompanion>{};
  final courses =
      await (db.select(db.courses)..where(
            (t) => t.instructorId.isIn(fromBuddyIds) | t.id.isIn(touched),
          ))
          .get();
  for (final course in courses) {
    final copy = await _instructorCopy(db, course, fromBuddyIds, toBuddyId);
    if (copy.instructorId.value == course.instructorId &&
        copy.instructorName.value == course.instructorName &&
        copy.instructorNumber.value == course.instructorNumber) {
      continue;
    }
    await _writeCourse(db, syncRepository, course.id, copy, now: now);
    courseOriginals[course.id] = CoursesCompanion(
      instructorId: Value(course.instructorId),
      instructorName: Value(course.instructorName),
      instructorNumber: Value(course.instructorNumber),
    );
  }

  return CourseInstructorMergeSnapshot(
    entryOriginals: originals,
    removedEntries: removed,
    courseOriginals: courseOriginals,
  );
}

/// [held], or the first of [others] with text in it when [held] has none.
String? _written(String? held, Iterable<String?> others) {
  bool hasText(String? text) => (text?.trim() ?? '').isNotEmpty;
  return hasText(held) ? held : others.where(hasText).firstOrNull ?? held;
}

/// The single-instructor columns [course] has after the merge: its first
/// Instructor's values, as a save writes them, or none. A course with no
/// entry, written by an older version, keeps its own and moves its link.
Future<CoursesCompanion> _instructorCopy(
  AppDatabase db,
  Course course,
  List<String> fromBuddyIds,
  String toBuddyId,
) async {
  final entries =
      await (db.select(db.courseInstructors)
            ..where((t) => t.courseId.equals(course.id))
            ..orderBy([
              (t) => OrderingTerm.asc(t.sortOrder),
              (t) => OrderingTerm.asc(t.createdAt),
            ]))
          .get();
  if (entries.isEmpty) {
    return CoursesCompanion(
      instructorId: Value(
        fromBuddyIds.contains(course.instructorId)
            ? toBuddyId
            : course.instructorId,
      ),
      instructorName: Value(course.instructorName),
      instructorNumber: Value(course.instructorNumber),
    );
  }
  final lead = entries
      .where(
        (e) =>
            CourseInstructorRole.fromSlug(e.role) ==
            CourseInstructorRole.instructor,
      )
      .firstOrNull;
  return CoursesCompanion(
    instructorId: Value(lead?.buddyId),
    instructorName: Value(lead?.name),
    instructorNumber: Value(lead?.number),
  );
}

/// Writes [values] on [row] and marks it for sync. Returns what [values]
/// replaced, holding only the values that changed.
Future<CourseInstructorsCompanion> _writeEntry(
  AppDatabase db,
  SyncRepository syncRepository,
  CourseInstructorRow row,
  CourseInstructorsCompanion values, {
  required int now,
}) async {
  await (db.update(db.courseInstructors)..where((t) => t.id.equals(row.id)))
      .write(values.copyWith(updatedAt: Value(now)));
  await syncRepository.markRecordPending(
    entityType: 'courseInstructors',
    recordId: row.id,
    localUpdatedAt: now,
  );
  Value<String?> before(String? held, Value<String?> written) =>
      held == written.value ? const Value.absent() : Value(held);
  return CourseInstructorsCompanion(
    buddyId: before(row.buddyId, values.buddyId),
    name: before(row.name, values.name),
    number: before(row.number, values.number),
  );
}

Future<void> _writeCourse(
  AppDatabase db,
  SyncRepository syncRepository,
  String courseId,
  CoursesCompanion values, {
  required int now,
}) async {
  await (db.update(db.courses)..where((t) => t.id.equals(courseId))).write(
    values.copyWith(updatedAt: Value(now)),
  );
  await syncRepository.markRecordPending(
    entityType: 'courses',
    recordId: courseId,
    localUpdatedAt: now,
  );
}

/// Undoes [repointCourseInstructorsForMerge] once the merged buddies exist
/// again: the entries kept and the courses get back the values the merge
/// changed, and removed entries are re-inserted under their own ids with
/// their tombstones dropped. Runs inside the caller's transaction and does
/// not notify.
Future<void> undoCourseInstructorMerge(
  AppDatabase db,
  SyncRepository syncRepository,
  CourseInstructorMergeSnapshot snapshot, {
  required int now,
}) async {
  for (final MapEntry(key: id, value: original)
      in snapshot.entryOriginals.entries) {
    await (db.update(db.courseInstructors)..where((t) => t.id.equals(id)))
        .write(original.copyWith(updatedAt: Value(now)));
    await syncRepository.markRecordPending(
      entityType: 'courseInstructors',
      recordId: id,
      localUpdatedAt: now,
    );
  }
  for (final row in snapshot.removedEntries) {
    final inserted = await db
        .into(db.courseInstructors)
        .insertReturningOrNull(
          row,
          onConflict: DoNothing<$CourseInstructorsTable, CourseInstructorRow>(
            target: const [],
          ),
        );
    if (inserted == null) continue;
    await syncRepository.removeDeletion(
      entityType: 'courseInstructors',
      recordId: row.id,
    );
    await syncRepository.markRecordPending(
      entityType: 'courseInstructors',
      recordId: row.id,
      localUpdatedAt: now,
    );
  }
  for (final MapEntry(key: courseId, value: original)
      in snapshot.courseOriginals.entries) {
    await _writeCourse(db, syncRepository, courseId, original, now: now);
  }
}
