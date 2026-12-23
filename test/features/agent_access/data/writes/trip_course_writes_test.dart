import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' hide Dive;
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';

import '../../../../helpers/test_database.dart';
import 'child_write_harness.dart';

/// The courses of a trip (issue #5913), as the trip and course pages keep
/// them.
void main() {
  late AppDatabase db;
  late ChildWriteHarness h;
  late String trip;
  late String course;

  Future<String> create(String entity, Map<String, Object?> values) async =>
      (await h.run([createOp(entity, values)])).created.single.id;

  Future<Object?> daysOf(String id) async =>
      (await h.one('trip_courses', id))!['days'];

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    h = ChildWriteHarness(db);
    await h.seed();
    trip = await create('trips', {
      'name': 'Red Sea',
      'start_date': '2027-03-12',
      'end_date': '2027-03-20',
    });
    course = await create('courses', {
      'name': 'Rescue',
      'agency': 'padi',
      'start_date': '2027-03-15',
    });
  });
  tearDown(() => tearDownTestDatabase());

  test('a course is put on a trip, given days, and taken off', () async {
    final link = await create('trip_courses', {
      'trip_id': trip,
      'course_id': course,
      'days': ['2027-03-16', '2027-03-15'],
    });
    expect((await h.one('trip_courses', link))!['course_id'], course);
    expect(await daysOf(link), ['2027-03-15', '2027-03-16']);
    expect(await h.records.list('trip_courses', parentId: trip), [link]);

    await h.run([
      updateOp('trip_courses', link, {
        'days': ['2027-03-17'],
      }),
    ]);
    expect(await daysOf(link), ['2027-03-17']);

    await h.run([
      updateOp('trip_courses', link, {'days': <String>[]}),
    ]);
    expect(await daysOf(link), isEmpty);

    await h.run([deleteOp('trip_courses', link)]);
    expect(await h.one('trip_courses', link), isNull);
  });

  test('a course already on the trip answers its own link', () async {
    final link = await create('trip_courses', {
      'trip_id': trip,
      'course_id': course,
    });

    final again = await create('trip_courses', {
      'trip_id': trip,
      'course_id': course,
      'days': ['2027-03-15'],
    });

    expect(again, link);
    expect(await daysOf(link), ['2027-03-15']);
  });

  test('a day that is not a date is refused', () async {
    final plan = await h.preview([
      createOp('trip_courses', {
        'trip_id': trip,
        'course_id': course,
        'days': ['2027-02-31'],
      }),
    ]);

    final block = plan.items.single.block!;
    expect(block.reason, BlockReason.invalidValue);
    expect(block.detail, contains('days'));
  });
}
