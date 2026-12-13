import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/event_scope_tombstone.dart';
import 'package:submersion/features/dive_log/data/services/user_event_preservation.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_database.dart';

/// Resync, reparse and a native re-download replace a dive's events; the
/// rows the diver authored (annotations among them) must survive every one
/// of them (#4109).
void main() {
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: 'd1', diveNumber: 1),
    );
    for (final id in ['c1', 'c2']) {
      await db.customStatement(
        'INSERT INTO dive_computers (id, name, created_at, updated_at) '
        'VALUES (?, ?, 1, 1)',
        [id, id],
      );
    }
  });
  tearDown(() => tearDownTestDatabase());

  Future<void> seed(String id, String source, {String? computerId}) =>
      db.customStatement(
        'INSERT INTO dive_profile_events '
        '(id, dive_id, timestamp, event_type, source, computer_id, created_at) '
        "VALUES (?, 'd1', 1, 'bookmark', ?, ?, 1)",
        [id, source, computerId],
      );

  test('nonUserEventIds lists imported and computed rows only', () async {
    await seed('u1', 'user');
    await seed('i1', 'imported', computerId: 'c1');
    await seed('i2', 'imported', computerId: 'c2');
    await seed('k1', 'computed');

    expect(
      await nonUserEventIds(db, 'd1'),
      unorderedEquals(['i1', 'i2', 'k1']),
    );
  });

  group('deleteReplacedEvents', () {
    Future<Set<(String, String)>> tombstones() async => {
      for (final t in await db.select(db.deletionLog).get())
        (t.entityType, t.recordId),
    };
    Future<Set<String>> remaining() async => {
      for (final r in await db.select(db.diveProfileEvents).get()) r.id,
    };

    test('scopes the tombstone to the rewriting computer, and tombstones '
        'any other event it deleted by its own id', () async {
      // A dive-wide scope would also take, on a peer, the events of a
      // computer this device never saw on the dive (another device's
      // Combine), which this rewrite never replaced.
      await seed('u1', 'user');
      await seed('i1', 'imported', computerId: 'c1');
      await seed('k1', 'computed');

      final deleted = await deleteReplacedEvents(
        db: db,
        sync: SyncRepository(database: db),
        diveId: 'd1',
        computerId: 'c1',
      );

      expect(deleted, 2);
      expect(await remaining(), {'u1'});
      expect(await tombstones(), {
        (EventScopeTombstone.entityType, 'd1|c1'),
        ('diveProfileEvents', 'k1'),
      });
    });

    test('onlyComputer leaves the other computers\' events', () async {
      await seed('i1', 'imported', computerId: 'c1');
      await seed('i2', 'imported', computerId: 'c2');
      await seed('k1', 'computed');

      await deleteReplacedEvents(
        db: db,
        sync: SyncRepository(database: db),
        diveId: 'd1',
        computerId: 'c1',
        onlyComputer: true,
      );

      expect(await remaining(), {'i2', 'k1'});
      expect(await tombstones(), {(EventScopeTombstone.entityType, 'd1|c1')});
    });

    test('a rewrite with no computer tombstones each event it deleted, '
        'never the whole dive', () async {
      await seed('u1', 'user');
      await seed('i1', 'imported', computerId: 'c1');
      await seed('k1', 'computed');

      await deleteReplacedEvents(
        db: db,
        sync: SyncRepository(database: db),
        diveId: 'd1',
        computerId: null,
      );

      expect(await remaining(), {'u1'});
      expect(await tombstones(), {
        ('diveProfileEvents', 'i1'),
        ('diveProfileEvents', 'k1'),
      });
    });

    test('deletes and logs nothing when no event qualifies, and never '
        'stages the diver\'s own', () async {
      await seed('u1', 'user');

      final deleted = await deleteReplacedEvents(
        db: db,
        sync: SyncRepository(database: db),
        diveId: 'd1',
        computerId: 'c1',
      );

      expect(deleted, 0);
      expect(await tombstones(), isEmpty);
      expect(
        (await db.select(db.syncRecords).get()).where(
          (r) => r.entityType == 'diveProfileEvents',
        ),
        isEmpty,
      );
    });
  });
}
