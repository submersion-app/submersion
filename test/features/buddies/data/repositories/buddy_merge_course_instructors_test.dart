import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' as db;
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart'
    as domain;

import '../../../../helpers/test_database.dart';

/// Merging buddies keeps their course instructor links (issue #5728): an
/// entry naming a duplicate moves to the survivor, two entries for the same
/// person on one course become one, and undo puts everything back.
void main() {
  late db.AppDatabase database;
  late BuddyRepository repository;
  const t = 1735689600000;

  setUp(() async {
    await setUpTestDatabase();
    repository = BuddyRepository();
    database = DatabaseService.instance.database;
    await database.customStatement(
      'INSERT INTO divers (id, name, created_at, updated_at) '
      "VALUES ('d1', 'Diver', $t, $t)",
    );
  });
  tearDown(tearDownTestDatabase);

  Future<String> buddy(String name) async => (await repository.createBuddy(
    domain.Buddy(
      id: '',
      name: name,
      notes: '',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    ),
  )).id;

  Future<void> course(String id, {String? instructorId}) =>
      database.customStatement(
        'INSERT INTO courses (id, diver_id, name, agency, start_date, '
        'instructor_id, created_at, updated_at) '
        "VALUES (?, 'd1', 'Course', 'padi', $t, ?, $t, $t)",
        [id, instructorId],
      );

  Future<void> entry(
    String id,
    String courseId,
    String buddyId,
    String role,
    int sortOrder,
  ) => database.customStatement(
    'INSERT INTO course_instructors (id, course_id, buddy_id, name, role, '
    "sort_order, created_at, updated_at) VALUES (?, ?, ?, 'X', ?, ?, $t, $t)",
    [id, courseId, buddyId, role, sortOrder],
  );

  Future<Map<String, Map<String, Object?>>> entries() async => {
    for (final r
        in await database
            .customSelect('SELECT * FROM course_instructors')
            .get())
      r.read<String>('id'): r.data,
  };

  Future<String?> courseInstructorId(String id) async =>
      (await database
              .customSelect(
                'SELECT instructor_id FROM courses WHERE id = ?',
                variables: [Variable.withString(id)],
              )
              .getSingle())
          .read<String?>('instructor_id');

  Future<Set<String>> tombstones() async => {
    for (final r
        in await database
            .customSelect(
              "SELECT record_id FROM deletion_log "
              "WHERE entity_type = 'courseInstructors'",
            )
            .get())
      r.read<String>('record_id'),
  };

  Future<domain.Buddy> survivorOf(String id) async =>
      (await repository.getBuddyById(id))!;

  test('an entry naming a duplicate moves to the survivor', () async {
    final s = await buddy('Sam');
    final d = await buddy('Sam D');
    await course('c1', instructorId: d);
    await entry('e1', 'c1', d, 'instructor', 0);

    await repository.mergeBuddies(
      mergedBuddy: await survivorOf(s),
      buddyIds: [s, d],
    );

    expect((await entries())['e1']!['buddy_id'], s);
    expect(await courseInstructorId('c1'), s);
  });

  test('both on one course keep the earlier entry and its role', () async {
    final s = await buddy('Sam');
    final d = await buddy('Sam D');
    await course('c1');
    await entry('es', 'c1', s, 'instructor', 0);
    await entry('ed', 'c1', d, 'assistantInstructor', 1);

    await repository.mergeBuddies(
      mergedBuddy: await survivorOf(s),
      buddyIds: [s, d],
    );

    final rows = await entries();
    expect(rows.keys, ['es']);
    expect(rows['es']!['role'], 'instructor');
    expect(await tombstones(), {'ed'});
  });

  test('a duplicate listed first keeps its entry, moved', () async {
    final s = await buddy('Sam');
    final d = await buddy('Sam D');
    await course('c1');
    await entry('ed', 'c1', d, 'assistantInstructor', 0);
    await entry('es', 'c1', s, 'instructor', 1);

    await repository.mergeBuddies(
      mergedBuddy: await survivorOf(s),
      buddyIds: [s, d],
    );

    final rows = await entries();
    expect(rows.keys, ['ed']);
    expect(rows['ed']!['buddy_id'], s);
    expect(rows['ed']!['role'], 'assistantInstructor');
  });

  test('undo puts every entry and the course link back', () async {
    final s = await buddy('Sam');
    final d = await buddy('Sam D');
    await course('c1', instructorId: d);
    await entry('es', 'c1', s, 'instructor', 0);
    await entry('ed', 'c1', d, 'assistantInstructor', 1);
    await course('c2');
    await entry('e2', 'c2', d, 'diveMaster', 0);

    final result = await repository.mergeBuddies(
      mergedBuddy: await survivorOf(s),
      buddyIds: [s, d],
    );
    await repository.undoMerge(result!.snapshot!);

    final rows = await entries();
    expect(rows.keys.toSet(), {'es', 'ed', 'e2'});
    expect(rows['ed']!['buddy_id'], d);
    expect(rows['ed']!['role'], 'assistantInstructor');
    expect(rows['e2']!['buddy_id'], d);
    expect(await courseInstructorId('c1'), d);
    expect(await tombstones(), isEmpty);
  });
}
