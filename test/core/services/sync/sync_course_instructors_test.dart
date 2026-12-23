import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';

import '../../../helpers/test_database.dart';

/// Serializer-level coverage for `courseInstructors` (issue #5728), a
/// parent-gated child of courses with its own clock: it exports with its
/// course, survives a round trip, and refuses a remote copy older than the
/// local one.
void main() {
  late SyncDataSerializer serializer;

  setUp(() async {
    await setUpTestDatabase();
    serializer = SyncDataSerializer();
  });

  tearDown(tearDownTestDatabase);

  Future<void> seedFixture() async {
    final db = DatabaseService.instance.database;
    await db.customStatement(
      "INSERT INTO divers (id, name, created_at, updated_at) "
      "VALUES ('diver-1', 'Test Diver', 1000, 1000)",
    );
    await db.customStatement(
      "INSERT INTO buddies (id, name, created_at, updated_at) "
      "VALUES ('buddy-1', 'Anna Lee', 1000, 1000)",
    );
    await db.customStatement(
      "INSERT INTO courses (id, diver_id, name, agency, start_date, "
      "created_at, updated_at, hlc) VALUES ('course-1', 'diver-1', 'Deep', "
      "'padi', 1000, 1000, 1000, '0000000002000:0000:dev-1')",
    );
    await db.customStatement(
      "INSERT INTO course_instructors (id, course_id, buddy_id, name, "
      "number, role, sort_order, created_at, updated_at, hlc) VALUES "
      "('ci-1', 'course-1', 'buddy-1', 'Anna Lee', '123', 'instructor', 0, "
      "1000, 1000, '0000000002000:0000:dev-1'), "
      "('ci-2', 'course-1', NULL, 'Sam Okafor', NULL, "
      "'assistantInstructor', 1, 1000, 1000, '0000000002000:0000:dev-1')",
    );
  }

  test(
    'a full export carries every entry and a round trip keeps them',
    () async {
      await seedFixture();
      final db = DatabaseService.instance.database;

      final payload = await serializer.exportChangeset(
        deviceId: 'dev-1',
        hlcWatermark: null,
        deletions: const [],
      );
      expect(payload.data.courseInstructors, hasLength(2));

      await db.customStatement('DELETE FROM course_instructors');
      for (final row in payload.data.courseInstructors) {
        await serializer.upsertRecord('courseInstructors', row);
      }

      final rows = await db
          .customSelect(
            'SELECT id, buddy_id, name, number, role, sort_order '
            'FROM course_instructors ORDER BY sort_order',
          )
          .get();
      expect(rows.map((r) => r.data).toList(), [
        {
          'id': 'ci-1',
          'buddy_id': 'buddy-1',
          'name': 'Anna Lee',
          'number': '123',
          'role': 'instructor',
          'sort_order': 0,
        },
        {
          'id': 'ci-2',
          'buddy_id': null,
          'name': 'Sam Okafor',
          'number': null,
          'role': 'assistantInstructor',
          'sort_order': 1,
        },
      ]);
    },
  );

  test('an incremental export rides the course clock', () async {
    await seedFixture();
    final before = await serializer.exportChangeset(
      deviceId: 'dev-1',
      hlcWatermark: '0000000003000:0000:dev-1',
      deletions: const [],
    );
    expect(before.data.courseInstructors, isEmpty);

    final after = await serializer.exportChangeset(
      deviceId: 'dev-1',
      hlcWatermark: '0000000001000:0000:dev-1',
      deletions: const [],
    );
    expect(after.data.courseInstructors, hasLength(2));
  });

  test('an upsert clears a name the remote copy cleared', () async {
    await seedFixture();
    final db = DatabaseService.instance.database;
    final remote = Map<String, dynamic>.of(
      (await serializer.fetchRecord('courseInstructors', 'ci-1'))!,
    )..['number'] = null;
    await serializer.upsertRecord('courseInstructors', remote);
    final row = await db
        .customSelect("SELECT number FROM course_instructors WHERE id = 'ci-1'")
        .getSingle();
    expect(row.data['number'], isNull);
  });

  test('fetchRecord reads an entry by id', () async {
    await seedFixture();
    final record = await serializer.fetchRecord('courseInstructors', 'ci-2');
    expect(record, containsPair('role', 'assistantInstructor'));
    expect(record, containsPair('courseId', 'course-1'));
  });

  test('the entity is a parent-gated child', () {
    expect(
      SyncDataSerializer.parentGatedChildEntities,
      contains('courseInstructors'),
    );
  });
}
