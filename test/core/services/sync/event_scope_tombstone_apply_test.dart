import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/event_scope_tombstone.dart';
import 'package:submersion/core/services/sync/hlc.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';

import '../../../helpers/changeset_test_helpers.dart';
import '../../../helpers/fake_cloud_storage_provider.dart';
import '../../../helpers/mock_providers.dart';
import '../../../helpers/test_database.dart';

/// A peer's scope tombstone (#1926) stands for every event on a dive, or
/// every event one computer recorded on it, that existed when the peer
/// deleted them. Applied here it must remove exactly those, and the merge
/// must not let a lagging peer's copy of one come back.
void main() {
  late AppDatabase db;
  late FakeCloudStorageProvider cloud;

  // The scope delete's clock and time. Event clocks are set around it.
  const deleteMs = 5000000;
  const deleteClock = Hlc(deleteMs, 0, 'peer');
  Hlc at(int offsetMs) => Hlc(deleteMs + offsetMs, 0, 'x');

  Future<void> addEvent(
    String id, {
    String? computerId,
    Hlc? hlc,
    int createdAt = 1000,
    String source = 'imported',
  }) async {
    await db.customStatement(
      'INSERT INTO dive_profile_events '
      '(id, dive_id, timestamp, event_type, computer_id, created_at, hlc, '
      'source) '
      "VALUES (?, 'd1', 60, 'bookmark', ?, ?, ?, ?)",
      [id, computerId, createdAt, hlc?.toString(), source],
    );
  }

  Future<Set<String>> eventIds() async =>
      (await db.select(db.diveProfileEvents).get()).map((e) => e.id).toSet();

  setUp(() async {
    db = await setUpTestDatabase();
    cloud = FakeCloudStorageProvider();
    await DiveRepository().createDive(
      createTestDiveWithBottomTime(id: 'd1', diveNumber: 1),
    );
    for (final c in ['c1', 'c2']) {
      await db.customStatement(
        'INSERT INTO dive_computers (id, name, created_at, updated_at) '
        'VALUES (?, ?, 1, 1)',
        [c, c],
      );
    }
    await SyncRepository().clearAllSyncRecords();
  });
  tearDown(() => DatabaseService.instance.resetForTesting());

  Future<void> pull({
    String peer = 'peer-b',
    List<Map<String, dynamic>> events = const [],
    Map<String, List<SyncDeletion>> deletions = const {},
    bool inlineBase = false,
  }) async {
    final data = SyncData(diveProfileEvents: events);
    await seedPeerBaseFromPayload(
      cloud,
      peer,
      SyncPayload(
        version: syncFormatVersion,
        exportedAt: deleteMs + 5000,
        deviceId: peer,
        checksum: sha256
            .convert(utf8.encode(jsonEncode(data.toJson())))
            .toString(),
        data: data,
        deletions: deletions,
      ),
    );
    final service = SyncService(
      syncRepository: SyncRepository(),
      serializer: SyncDataSerializer(),
      cloudProvider: cloud,
    );
    // The base apply has a second, inline path for when its parse worker
    // cannot start; both build the same-payload contradictions.
    if (inlineBase) {
      service.baseParseClientSpawn = (_, {gzipped = false}) async =>
          throw StateError('forced inline base apply');
    }
    final result = await service.performSync();
    expect(result.status, isNot(SyncResultStatus.error));
  }

  Future<void> applyChangeset({
    required List<Map<String, dynamic>> events,
    required Map<String, List<SyncDeletion>> deletions,
  }) async {
    final data = SyncData(diveProfileEvents: events);
    await SyncService(
      syncRepository: SyncRepository(),
      serializer: SyncDataSerializer(),
    ).debugApplyPayload(
      SyncPayload(
        version: syncFormatVersion,
        exportedAt: deleteMs + 5000,
        deviceId: 'peer-b',
        checksum: sha256
            .convert(utf8.encode(jsonEncode(data.toJson())))
            .toString(),
        data: data,
        deletions: deletions,
      ),
    );
  }

  Map<String, List<SyncDeletion>> scope(String recordId, {Hlc? clock}) => {
    EventScopeTombstone.entityType: [
      SyncDeletion(
        id: recordId,
        deletedAt: deleteMs,
        hlc: (clock ?? deleteClock).toString(),
      ),
    ],
  };

  test('a dive scope deletes every older event and keeps newer ones', () async {
    await addEvent('e-old', computerId: 'c1', hlc: at(-1000));
    await addEvent('e-old-2', computerId: 'c2', hlc: at(-1));
    await addEvent('e-tie', hlc: at(0).copyWithNode('peer'));
    await addEvent('e-new', computerId: 'c1', hlc: at(1000));

    await pull(deletions: scope('d1'));

    expect(await eventIds(), {'e-new'});
  });

  test('a dive scope leaves a user annotation older than the tombstone '
      'alone', () async {
    // A resync on the other device kept its user events and re-stamped them,
    // but an annotation made here before that resync reached us still
    // carries its older clock (#4109).
    await addEvent('e-user', source: 'user', hlc: at(-1000));
    await addEvent('e-old', computerId: 'c1', hlc: at(-1000));

    await pull(deletions: scope('d1'));

    expect(await eventIds(), {'e-user'});
  });

  test('a computer scope leaves other computers and unowned events', () async {
    await addEvent('e-c1', computerId: 'c1', hlc: at(-1000));
    await addEvent('e-c2', computerId: 'c2', hlc: at(-1000));
    await addEvent('e-none', hlc: at(-1000));

    await pull(deletions: scope('d1|c1'));

    expect(await eventIds(), {'e-c2', 'e-none'});
  });

  test('an event with no clock is judged by its creation time', () async {
    await addEvent('e-legacy-old', createdAt: deleteMs - 1);
    await addEvent('e-legacy-new', createdAt: deleteMs + 1);

    await pull(deletions: scope('d1'));

    expect(await eventIds(), {'e-legacy-new'});
  });

  /// Marks [id] as changed here and not published, and gives it back the
  /// clock [hlc], which marking it replaced.
  Future<void> markPending(String id, {Hlc? hlc}) async {
    await SyncRepository().markRecordPending(
      entityType: 'diveProfileEvents',
      recordId: id,
      localUpdatedAt: 1,
    );
    await db.customStatement(
      'UPDATE dive_profile_events SET hlc = ? WHERE id = ?',
      [hlc?.toString(), id],
    );
  }

  test('a pending event goes when the delete is later, and stays when it is '
      'not', () async {
    await addEvent('e-before');
    await markPending('e-before', hlc: at(-1000));
    await addEvent('e-after');
    await markPending('e-after', hlc: at(1000));

    await pull(deletions: scope('d1'));

    expect(await eventIds(), {'e-after'});
  });

  test('an event deleted with its scope comes back with a later edit, '
      'although its mark still stands here', () async {
    await addEvent('e-edited', hlc: at(-1000));
    final edited = {
      ...(await SyncDataSerializer().fetchRecord(
        'diveProfileEvents',
        'e-edited',
      ))!,
      'hlc': at(2000).toString(),
    };
    await pull(deletions: scope('d1'));
    expect(await eventIds(), isEmpty);
    // As on a device that syncs only nearby, where no publish ends it.
    await markPending('e-edited');

    await pull(peer: 'peer-c', events: [edited]);

    expect(await eventIds(), {'e-edited'});
  });

  test('a pending event with no clock survives', () async {
    await addEvent('e-pending');
    await markPending('e-pending');

    await pull(deletions: scope('d1'));

    expect(await eventIds(), {'e-pending'});
  });

  group('a delete for the whole dive, from a device that never had one of its '
      'computers', () {
    // As an older version's re-parse logs it: one delete for the dive, and
    // fresh events of the one computer it knew.
    Future<List<Map<String, dynamic>>> seed() async {
      await addEvent('e-c1', computerId: 'c1');
      await markPending('e-c1', hlc: at(-1000));
      await addEvent('e-c2', computerId: 'c2');
      await markPending('e-c2', hlc: at(-1000));
      return [
        {
          ...(await SyncDataSerializer().fetchRecord(
            'diveProfileEvents',
            'e-c1',
          ))!,
          'id': 'e-fresh',
          'hlc': at(1000).toString(),
        },
      ];
    }

    for (final inline in [false, true]) {
      test('leaves that computer\'s pending events'
          '${inline ? ', through a base file applied inline' : ''}', () async {
        final events = await seed();

        await pull(events: events, deletions: scope('d1'), inlineBase: inline);

        expect(await eventIds(), {'e-fresh', 'e-c2'});
      });
    }

    test('leaves them through a changeset', () async {
      final events = await seed();

      await applyChangeset(events: events, deletions: scope('d1'));

      expect(await eventIds(), {'e-fresh', 'e-c2'});
    });
  });

  test(
    'the scope is stored for relay with the deleting peer\'s clock',
    () async {
      await pull(deletions: scope('d1|c1'));

      final logged = (await SyncRepository().getAllDeletions()).single;
      expect(logged.entityType, EventScopeTombstone.entityType);
      expect(logged.recordId, 'd1|c1');
      expect(logged.originHlc, deleteClock.toString());
      expect(logged.deletedAt, deleteMs);
    },
  );

  test('a lagging peer cannot bring a scope-deleted event back', () async {
    await addEvent('e-old', computerId: 'c1', hlc: at(-1000));
    final stale = (await SyncDataSerializer().fetchRecord(
      'diveProfileEvents',
      'e-old',
    ))!;

    await pull(deletions: scope('d1'));
    expect(await eventIds(), isEmpty);

    // Another peer that had not heard of the delete republishes the event,
    // and also carries one it created after the delete.
    await pull(
      peer: 'peer-c',
      events: [
        stale,
        {...stale, 'id': 'e-later', 'hlc': at(2000).toString()},
      ],
    );

    expect(await eventIds(), {'e-later'});
  });

  group('an event the same payload also sends live', () {
    // A publisher that sends an event live beside a scope covering it still
    // holds that event. As with a per-row tombstone the same payload
    // contradicts, its live row is the publisher's current truth and wins.
    Future<Map<String, dynamic>> seedLiveAndOther() async {
      await addEvent('e-live', computerId: 'c1', hlc: at(-1000));
      await addEvent('e-other', computerId: 'c1', hlc: at(-1000));
      return (await SyncDataSerializer().fetchRecord(
        'diveProfileEvents',
        'e-live',
      ))!;
    }

    test('through a base file', () async {
      final live = await seedLiveAndOther();

      await pull(events: [live], deletions: scope('d1'));

      expect(await eventIds(), {'e-live'});
    });

    test('and survives a later copy of the same scope', () async {
      // The scope is stored and relayed here, so another peer's copy of it
      // arrives later without the live row. The kept event takes a clock
      // newer than the scope and is published, so no copy of the scope, here
      // or downstream, covers it any more.
      final live = await seedLiveAndOther();

      await pull(events: [live], deletions: scope('d1'));
      final kept = (await SyncDataSerializer().fetchRecord(
        'diveProfileEvents',
        'e-live',
      ))!;
      expect(
        Hlc.parse(kept['hlc'] as String).compareTo(deleteClock),
        greaterThan(0),
      );
      // Published with that clock: this device's log now reaches past it.
      final manifest = await ownManifest(
        cloud,
        await SyncRepository().getDeviceId(),
      );
      expect(
        Hlc.parse(
          manifest!.publishedHlcHigh!,
        ).compareTo(Hlc.parse(kept['hlc'] as String)),
        greaterThanOrEqualTo(0),
      );

      await pull(peer: 'peer-c', deletions: scope('d1'));

      expect(await eventIds(), {'e-live'});
    });

    test('through a base file applied inline', () async {
      final live = await seedLiveAndOther();

      await pull(events: [live], deletions: scope('d1'), inlineBase: true);

      expect(await eventIds(), {'e-live'});
    });

    test('through a changeset', () async {
      final live = await seedLiveAndOther();
      await applyChangeset(events: [live], deletions: scope('d1'));

      expect(await eventIds(), {'e-live'});
    });
  });

  test('counts the events a scope deleted, not the scope itself', () async {
    await addEvent('e1', hlc: at(-1000));
    await addEvent('e2', hlc: at(-1000));
    Future<int> apply() async {
      const data = SyncData();
      final result =
          await SyncService(
            syncRepository: SyncRepository(),
            serializer: SyncDataSerializer(),
          ).debugApplyPayload(
            SyncPayload(
              version: syncFormatVersion,
              exportedAt: deleteMs + 5000,
              deviceId: 'peer-b',
              checksum: sha256
                  .convert(utf8.encode(jsonEncode(data.toJson())))
                  .toString(),
              data: data,
              deletions: scope('d1'),
            ),
          );
      return result.recordsApplied;
    }

    expect(await apply(), 2);
    // A relayed copy of the same scope finds nothing left to delete.
    expect(await apply(), 0);
  });

  test('a malformed scope deletes nothing and the sync goes on', () async {
    await addEvent('e1', hlc: at(-1000));

    await pull(deletions: scope('d1|c1|extra'));

    expect(await eventIds(), {'e1'});
  });
}

extension on Hlc {
  Hlc copyWithNode(String node) => Hlc(physicalTime, counter, node);
}
