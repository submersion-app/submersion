import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/courses/data/repositories/course_repository.dart';

import '../../../../helpers/test_database.dart';

/// Deleting a course leaves the trip cost lines that paid for it, with their
/// link cleared in a way peers learn of (issue #5959).
void main() {
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    for (final sql in [
      "INSERT INTO divers (id, name, created_at, updated_at) "
          "VALUES ('d1', 'Diver', 0, 0)",
      "INSERT INTO trips (id, name, start_date, end_date, created_at, "
          "updated_at) VALUES ('t1', 'Red Sea', 0, 0, 0, 0)",
      "INSERT INTO courses (id, diver_id, name, agency, start_date, "
          "created_at, updated_at) VALUES ('co', 'd1', 'AOW', 'padi', 0, 0, 0)",
      "INSERT INTO trip_costs (id, trip_id, diver_id, kind, unit_amount, "
          "status, course_id, created_at, updated_at) "
          "VALUES ('a', 't1', 'd1', 'course', 350, 'paid', 'co', 0, 0), "
          "('b', 't1', 'd1', 'boatFee', 20, 'paid', NULL, 0, 0)",
    ]) {
      await db.customStatement(sql);
    }
  });
  tearDown(tearDownTestDatabase);

  test('the line stays, unlinked and pending', () async {
    await CourseRepository().deleteCourse('co');
    final lines = await db.select(db.tripCosts).get();
    expect(lines, hasLength(2));
    final a = lines.firstWhere((l) => l.id == 'a');
    expect(a.courseId, isNull);
    expect(a.unitAmount, 350);
    expect(a.hlc, isNotNull);
    expect(lines.firstWhere((l) => l.id == 'b').hlc, isNull);
    final pending = await db
        .customSelect(
          "SELECT record_id FROM sync_records WHERE entity_type = 'tripCosts' "
          "AND sync_status = 'pending'",
        )
        .get();
    expect(pending.single.read<String>('record_id'), 'a');
  });
}
