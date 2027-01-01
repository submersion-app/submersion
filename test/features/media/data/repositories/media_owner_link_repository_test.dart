import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/owner_link_identity.dart';
import 'package:submersion/features/media/data/repositories/media_owner_link_repository.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';

import '../../../../helpers/test_database.dart';

/// The records a photo belongs to (issue #5272).
void main() {
  late AppDatabase db;
  late MediaOwnerLinkRepository repo;

  const dive1 = MediaOwnerRef(MediaOwnerKind.dive, 'd1');
  const dive2 = MediaOwnerRef(MediaOwnerKind.dive, 'd2');
  const trip = MediaOwnerRef(MediaOwnerKind.trip, 't1');
  const site = MediaOwnerRef(MediaOwnerKind.site, 's1');

  Future<void> media(String id, {String fileType = 'photo'}) =>
      db.customStatement(
        'INSERT INTO media (id, file_path, file_type, created_at, updated_at) '
        "VALUES ('$id', '', '$fileType', 1, 1)",
      );

  Future<int> tombstones(String id) async =>
      (await db
              .customSelect(
                'SELECT COUNT(*) AS n FROM deletion_log '
                "WHERE entity_type = 'mediaOwnerLinks' AND record_id = '$id'",
              )
              .getSingle())
          .read<int>('n');

  setUp(() async {
    db = await setUpTestDatabase();
    repo = MediaOwnerLinkRepository();
    await db.customStatement(
      'INSERT INTO divers (id, name, created_at, updated_at) '
      "VALUES ('me', 'me', 0, 0)",
    );
    for (final id in ['d1', 'd2']) {
      await db.customStatement(
        "INSERT INTO dives (id, dive_date_time, created_at, updated_at) VALUES ('$id', 0, 0, 0)",
      );
    }
    await db.customStatement(
      "INSERT INTO dive_sites (id, name, created_at, updated_at) VALUES ('s1', 's1', 0, 0)",
    );
    await db.customStatement(
      'INSERT INTO trips (id, name, start_date, end_date, created_at, '
      "updated_at) VALUES ('t1', 'Trip', 0, 0, 0, 0)",
    );
    await media('m1');
  });

  tearDown(tearDownTestDatabase);

  test('link is idempotent and reports false the second time', () async {
    expect(await repo.link('m1', site), isTrue);
    expect(await repo.link('m1', site), isFalse);

    expect(await repo.ownersOf('m1'), const MediaOwners([site]));
  });

  test('a photo linked to two dives lists both, oldest first', () async {
    await repo.link('m1', dive1);
    await repo.link('m1', dive2);

    expect((await repo.ownersOf('m1')).idsOf(MediaOwnerKind.dive), [
      'd1',
      'd2',
    ]);
  });

  test('linking a dive drops the trip link', () async {
    await repo.link('m1', trip);
    await repo.link('m1', dive1);

    expect(await repo.ownersOf('m1'), const MediaOwners([dive1]));
  });

  test('unlink writes a tombstone the owner-column trigger respects', () async {
    await repo.link('m1', dive1);
    await repo.unlink('m1', dive1);
    expect(await tombstones(mediaOwnerLinkId('m1', 'dive', 'd1')), 1);

    // An older peer re-sending the column brings nothing back.
    await db.customStatement("UPDATE media SET dive_id = 'd1' WHERE id = 'm1'");

    expect((await repo.ownersOf('m1')).isEmpty, isTrue);
  });

  test('relinking clears the tombstone', () async {
    await repo.link('m1', dive1);
    await repo.unlink('m1', dive1);

    expect(await repo.link('m1', dive1), isTrue);
    expect(await tombstones(mediaOwnerLinkId('m1', 'dive', 'd1')), 0);
  });

  test('ownersOfMany reads 600 items in chunks', () async {
    for (var i = 0; i < 600; i++) {
      await media('x$i');
      await repo.link('x$i', site);
    }

    final owners = await repo.ownersOfMany([
      for (var i = 0; i < 600; i++) 'x$i',
    ]);

    expect(owners.length, 600);
    expect(owners['x599'], const MediaOwners([site]));
  });

  test('linking a signature that has its dive throws', () async {
    await media('sig', fileType: 'instructor_signature');
    await repo.link('sig', dive1);

    expect(() => repo.link('sig', dive2), throwsStateError);
  });

  test('unlinkAllOf removes every link to an owner, tombstoned', () async {
    await media('m2');
    await repo.link('m1', site);
    await repo.link('m2', site);

    expect(await repo.unlinkAllOf(site), {'m1', 'm2'});
    expect(await repo.mediaIdsOf(site), isEmpty);
    expect(await tombstones(mediaOwnerLinkId('m2', 'site', 's1')), 1);
  });

  test('a link to an owner that does not exist is skipped', () async {
    expect(
      await repo.link('m1', const MediaOwnerRef(MediaOwnerKind.dive, 'gone')),
      isFalse,
    );
  });

  test('a new link is marked pending for sync', () async {
    await repo.link('m1', site);

    final pending = await SyncRepository().getPendingRecords();
    expect(
      pending.map((r) => r.recordId),
      contains(mediaOwnerLinkId('m1', 'site', 's1')),
    );
  });

  // Linking from a record page tells sync, as the column write it replaced
  // did; a sitting passes notify: false and tells sync once at its commit.
  test('a link made with notify tells sync; one without does not', () async {
    var told = 0;
    final sub = SyncEventBus.changes.listen((_) => told++);
    addTearDown(sub.cancel);

    await repo.linkAll(['m1'], site);
    await Future<void>.delayed(Duration.zero);
    expect(told, 1);

    await repo.link('m1', dive1, notify: false);
    await Future<void>.delayed(Duration.zero);
    expect(told, 1);
  });

  // Issue #5272: a species tagged on a photo on several dives is a sighting
  // on the dive it was taken on.
  group('the dive a photo was taken on', () {
    const hour = 3600000;

    Future<void> dive(String id, int start, {int? exit, int? runtime}) =>
        db.customStatement(
          'UPDATE dives SET dive_date_time = ?, entry_time = ?, '
          'exit_time = ?, runtime = ? WHERE id = ?',
          [start, start, exit, runtime, id],
        );

    Future<void> takenAt(int millis) => db.customStatement(
      'UPDATE media SET taken_at = ? WHERE id = ?',
      [millis, 'm1'],
    );

    setUp(() async {
      await dive('d1', 10 * hour, exit: 11 * hour);
      await dive('d2', 14 * hour, runtime: 3000);
      await repo.link('m1', dive1);
      await repo.link('m1', dive2);
    });

    test('the linked dive whose window holds the photo', () async {
      await takenAt(14 * hour + 600000);
      expect(await repo.diveTakenOn('m1'), 'd2');
    });

    test('a shot just after surfacing still counts', () async {
      await takenAt(11 * hour + 1800000);
      expect(await repo.diveTakenOn('m1'), 'd1');
    });

    test('outside every dive: the first dive link', () async {
      await takenAt(20 * hour);
      expect(await repo.diveTakenOn('m1'), 'd1');
    });

    test('no dive link: none', () async {
      await repo.unlink('m1', dive1);
      await repo.unlink('m1', dive2);
      expect(await repo.diveTakenOn('m1'), isNull);
    });
  });
}
