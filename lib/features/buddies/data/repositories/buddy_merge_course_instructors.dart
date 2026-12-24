import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';

/// What a buddy merge did to course instructors (issue #5728), so its undo
/// can put them back: each moved entry's original buddy, the entries it
/// removed because the same person was already on that course, and each
/// course whose single-instructor link moved.
class CourseInstructorMergeSnapshot {
  final Map<String, String> entryOriginalBuddyIds;
  final List<CourseInstructorRow> removedEntries;
  final Map<String, String> courseOriginalInstructorIds;

  const CourseInstructorMergeSnapshot({
    this.entryOriginalBuddyIds = const {},
    this.removedEntries = const [],
    this.courseOriginalInstructorIds = const {},
  });
}

/// Moves the course instructor entries naming [fromBuddyIds] to [toBuddyId]
/// for a buddy merge about to delete [fromBuddyIds], whose delete would
/// otherwise clear the links. Where the merged people now appear twice on
/// one course, the entry listed first stays, with its role, and the others
/// are deleted and tombstoned. Each course's single-instructor link moves
/// too. Runs inside the caller's transaction and does not notify.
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

  final originals = <String, String>{};
  final removed = <CourseInstructorRow>[];
  final kept = <String>{};
  for (final row in rows) {
    if (!touched.contains(row.courseId)) continue;
    if (!kept.add(row.courseId)) {
      await (db.delete(
        db.courseInstructors,
      )..where((t) => t.id.equals(row.id))).go();
      await syncRepository.logDeletion(
        entityType: 'courseInstructors',
        recordId: row.id,
      );
      removed.add(row);
      continue;
    }
    if (row.buddyId == toBuddyId) continue;
    await (db.update(
      db.courseInstructors,
    )..where((t) => t.id.equals(row.id))).write(
      CourseInstructorsCompanion(
        buddyId: Value(toBuddyId),
        updatedAt: Value(now),
      ),
    );
    await syncRepository.markRecordPending(
      entityType: 'courseInstructors',
      recordId: row.id,
      localUpdatedAt: now,
    );
    originals[row.id] = row.buddyId!;
  }

  final courseOriginals = <String, String>{};
  for (final course in await (db.select(
    db.courses,
  )..where((t) => t.instructorId.isIn(fromBuddyIds))).get()) {
    await (db.update(db.courses)..where((t) => t.id.equals(course.id))).write(
      CoursesCompanion(instructorId: Value(toBuddyId), updatedAt: Value(now)),
    );
    await syncRepository.markRecordPending(
      entityType: 'courses',
      recordId: course.id,
      localUpdatedAt: now,
    );
    courseOriginals[course.id] = course.instructorId!;
  }

  return CourseInstructorMergeSnapshot(
    entryOriginalBuddyIds: originals,
    removedEntries: removed,
    courseOriginalInstructorIds: courseOriginals,
  );
}

/// Undoes [repointCourseInstructorsForMerge] once the merged buddies exist
/// again: moved entries and course links go back to their buddy, and removed
/// entries are re-inserted under their own ids with their tombstones
/// dropped. Runs inside the caller's transaction and does not notify.
Future<void> undoCourseInstructorMerge(
  AppDatabase db,
  SyncRepository syncRepository,
  CourseInstructorMergeSnapshot snapshot, {
  required int now,
}) async {
  for (final MapEntry(key: id, value: buddyId)
      in snapshot.entryOriginalBuddyIds.entries) {
    await (db.update(
      db.courseInstructors,
    )..where((t) => t.id.equals(id))).write(
      CourseInstructorsCompanion(
        buddyId: Value(buddyId),
        updatedAt: Value(now),
      ),
    );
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
  for (final MapEntry(key: courseId, value: buddyId)
      in snapshot.courseOriginalInstructorIds.entries) {
    await (db.update(db.courses)..where((t) => t.id.equals(courseId))).write(
      CoursesCompanion(instructorId: Value(buddyId), updatedAt: Value(now)),
    );
    await syncRepository.markRecordPending(
      entityType: 'courses',
      recordId: courseId,
      localUpdatedAt: now,
    );
  }
}
