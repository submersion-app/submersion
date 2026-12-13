import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' hide Dive;
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';

import '../../../../helpers/test_database.dart';
import 'child_write_harness.dart';

/// Trips not dated yet through the agent (issue #5287): one can be made
/// with no dates and dated later, never with only one, and it takes no
/// itinerary days until it has dates.
void main() {
  late AppDatabase db;
  late ChildWriteHarness h;

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    h = ChildWriteHarness(db);
    await h.seed();
  });
  tearDown(() => tearDownTestDatabase());

  Future<String> createdUndated() async => (await h.run([
    createOp('trips', {'name': 'Raja Ampat'}),
  ])).created.single.id;

  test('a trip is made with no dates and dated later', () async {
    final id = await createdUndated();
    final doc = (await h.one('trips', id))!;
    expect(doc['start_date'], isNull);
    expect(doc['end_date'], isNull);

    await h.run([
      updateOp('trips', id, {'name': 'Raja Ampat 2027'}),
    ]);
    expect((await h.one('trips', id))!['start_date'], isNull);

    await h.run([
      updateOp('trips', id, {
        'start_date': '2027-03-03',
        'end_date': '2027-03-10',
      }),
    ]);
    final dated = (await h.one('trips', id))!;
    expect(dated['start_date'], '2027-03-03');
    expect(dated['end_date'], '2027-03-10');
  });

  test('an edit that names no date keeps a dated trip dated', () async {
    final id = (await h.run([
      createOp('trips', {
        'name': 'Red Sea',
        'start_date': '2024-03-10',
        'end_date': '2024-03-12',
      }),
    ])).created.single.id;

    await h.run([
      updateOp('trips', id, {'notes': 'Wrecks'}),
    ]);

    expect((await h.one('trips', id))!['start_date'], '2024-03-10');
  });

  test('a trip with only one date is refused', () async {
    final plan = await h.preview([
      createOp('trips', {'name': 'Half', 'start_date': '2027-03-03'}),
    ]);
    expect(plan.items.single.block!.reason, BlockReason.invalidValue);
  });

  test('a liveaboard with no dates gets no days, and an undated trip takes '
      'none', () async {
    final plan = await h.preview([
      createOp('trips', {'name': 'Boat', 'trip_type': 'liveaboard'}),
    ]);
    expect(plan.items.single.block, isNull);
    expect(plan.items.single.alsoCreates['trip_itinerary_days'] ?? 0, 0);

    final id = await createdUndated();
    final day = await h.preview([
      createOp('itinerary_days', {'trip_id': id, 'day_date': '2027-03-03'}),
    ]);
    expect(day.items.single.block!.reason, BlockReason.invalidValue);
  });
}
