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

  Future<void> course(
    String id, {
    String? instructorId,
    String? instructorName,
  }) => database.customStatement(
    'INSERT INTO courses (id, diver_id, name, agency, start_date, '
    'instructor_id, instructor_name, created_at, updated_at) '
    "VALUES (?, 'd1', 'Course', 'padi', $t, ?, ?, $t, $t)",
    [id, instructorId, instructorName],
  );

  Future<void> entry(
    String id,
    String courseId,
    String buddyId,
    String role,
    int sortOrder, {
    String? name = 'X',
    String? number,
  }) => database.customStatement(
    'INSERT INTO course_instructors (id, course_id, buddy_id, name, number, '
    'role, sort_order, created_at, updated_at) '
    'VALUES (?, ?, ?, ?, ?, ?, ?, $t, $t)',
    [id, courseId, buddyId, name, number, role, sortOrder],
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

  /// The course's old columns: its instructor's buddy, name and number.
  Future<List<Object?>> courseCopy(String id) async =>
      (await database
              .customSelect(
                'SELECT instructor_id, instructor_name, instructor_number '
                'FROM courses WHERE id = ?',
                variables: [Variable.withString(id)],
              )
              .getSingle())
          .data
          .values
          .toList();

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

  test('the entry kept takes the name and number only the other had, and '
      'undo takes them back', () async {
    final s = await buddy('Sam');
    final d = await buddy('Sam D');
    await course('c1', instructorId: s);
    await entry('es', 'c1', s, 'instructor', 0, name: null);
    await entry('ed', 'c1', d, 'instructor', 1, name: 'Sam D', number: '123');

    final result = await repository.mergeBuddies(
      mergedBuddy: await survivorOf(s),
      buddyIds: [s, d],
    );

    final kept = (await entries()).values.single;
    expect([kept['id'], kept['name'], kept['number']], ['es', 'Sam D', '123']);
    expect(await courseCopy('c1'), [s, 'Sam D', '123']);

    await repository.undoMerge(result!.snapshot!);

    final rows = await entries();
    expect([rows['es']!['name'], rows['es']!['number']], [null, null]);
    expect([rows['ed']!['name'], rows['ed']!['number']], ['Sam D', '123']);
    expect(await courseCopy('c1'), [s, null, null]);
  });

  test('a name and number the kept entry has stay', () async {
    final s = await buddy('Sam');
    final d = await buddy('Sam D');
    await course('c1');
    await entry('es', 'c1', s, 'instructor', 0, name: 'Sam', number: '1');
    await entry('ed', 'c1', d, 'instructor', 1, name: 'Sam D', number: '2');

    await repository.mergeBuddies(
      mergedBuddy: await survivorOf(s),
      buddyIds: [s, d],
    );

    final kept = (await entries()).values.single;
    expect([kept['name'], kept['number']], ['Sam', '1']);
  });

  test('the course copy moves to the first Instructor left, and undo puts '
      'it back', () async {
    final s = await buddy('Sam');
    final d = await buddy('Sam D');
    final kim = await buddy('Kim');
    await course('c1', instructorId: s, instructorName: 'Sam');
    await entry('ed', 'c1', d, 'assistantInstructor', 0, name: 'Sam D');
    await entry('es', 'c1', s, 'instructor', 1, name: 'Sam');
    await entry('ek', 'c1', kim, 'instructor', 2, name: 'Kim', number: '7');

    final result = await repository.mergeBuddies(
      mergedBuddy: await survivorOf(s),
      buddyIds: [s, d],
    );

    expect((await entries()).keys.toSet(), {'ed', 'ek'});
    expect(await courseCopy('c1'), [kim, 'Kim', '7']);

    await repository.undoMerge(result!.snapshot!);
    expect(await courseCopy('c1'), [s, 'Sam', null]);
  });

  // Written by an older version: the course names the buddy, and no entry is
  // stored for it.
  test('a course with no entry keeps its name and moves its link', () async {
    final s = await buddy('Sam');
    final d = await buddy('Sam D');
    await course('c1', instructorId: d, instructorName: 'Sam D');

    await repository.mergeBuddies(
      mergedBuddy: await survivorOf(s),
      buddyIds: [s, d],
    );

    expect(await courseCopy('c1'), [s, 'Sam D', null]);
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
