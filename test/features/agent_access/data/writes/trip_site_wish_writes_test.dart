import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' hide Dive;
import 'package:submersion/core/services/sync/sync_coordinator.dart';

import '../../../../helpers/test_database.dart';
import 'child_write_harness.dart';

/// A trip's site wish list, as the trip page keeps it.
void main() {
  late AppDatabase db;
  late ChildWriteHarness h;

  Future<String> create(String entity, Map<String, Object?> values) async =>
      (await h.run([createOp(entity, values)])).created.single.id;

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    h = ChildWriteHarness(db);
    await h.seed();
  });
  tearDown(() => tearDownTestDatabase());

  test('a wish is made, ticked off, and removed', () async {
    final trip = await create('trips', {
      'name': 'Raja Ampat',
      'start_date': '2026-12-05',
      'end_date': '2026-12-12',
    });
    final site = await create('sites', {'name': 'Cape Kri'});

    final wish = await create('trip_site_wishes', {
      'trip_id': trip,
      'site_id': site,
    });
    var doc = (await h.one('trip_site_wishes', wish))!;
    expect(doc['site_id'], site);
    expect(doc['checked_off'], isFalse);
    expect(doc['checked_off_at'], isNull);

    await h.run([
      updateOp('trip_site_wishes', wish, {'checked_off': true}),
    ]);
    doc = (await h.one('trip_site_wishes', wish))!;
    expect(doc['checked_off'], isTrue);
    expect(doc['checked_off_at'], isNotNull);

    expect(await h.records.list('trip_site_wishes', parentId: trip), [wish]);

    await h.run([deleteOp('trip_site_wishes', wish)]);
    expect(await h.one('trip_site_wishes', wish), isNull);
  });

  test(
    'a wish whose site is claimed meanwhile answers the stored id',
    () async {
      final trip = await create('trips', {
        'name': 'Raja Ampat',
        'start_date': '2026-12-05',
        'end_date': '2026-12-12',
      });
      final site = await create('sites', {'name': 'Cape Kri'});
      // Another write claims the pair just before the agent's wish lands.
      await db.customStatement(
        'CREATE TEMP TRIGGER claim_pair BEFORE INSERT ON trip_site_wishes '
        "WHEN NEW.id <> 'theirs' BEGIN "
        'INSERT OR IGNORE INTO trip_site_wishes '
        '(id, trip_id, site_id, created_at, updated_at) '
        "VALUES ('theirs', NEW.trip_id, NEW.site_id, 0, 0); END",
      );
      addTearDown(() => db.customStatement('DROP TRIGGER claim_pair'));

      final wish = await create('trip_site_wishes', {
        'trip_id': trip,
        'site_id': site,
      });
      expect(wish, 'theirs');
      expect(await h.one('trip_site_wishes', wish), isNotNull);
    },
  );
}
