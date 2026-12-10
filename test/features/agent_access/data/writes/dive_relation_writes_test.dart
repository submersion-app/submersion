import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' hide Dive;
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';
import 'package:submersion/features/buddies/data/repositories/buddy_repository.dart';

import '../../../../helpers/test_database.dart';
import '../records/record_harness.dart';
import 'child_write_harness.dart';

/// A dive's buddies with their roles, the trip it is on and its dive center,
/// as the dive edit page saves them.
void main() {
  late AppDatabase db;
  late ChildWriteHarness h;

  Future<String> make(String entity, Map<String, Object?> values) async =>
      (await h.run([createOp(entity, values)])).created.single.id;

  Map<String, Object?> relate(String id, String relation, List<String> add) => {
    ...updateOp('dives', id, {}),
    'relations': {
      relation: {'add': add},
    },
  };

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    h = ChildWriteHarness(db);
    await h.seed();
  });
  tearDown(() => tearDownTestDatabase());

  test('a dive\'s buddies are set with roles', () async {
    final rui = await make('buddies', {'name': 'Rui'});
    final ana = await make('buddies', {'name': 'Ana'});

    await h.run([
      updateOp('dives', 'd1', {
        'buddy_roles': {
          rui: ['instructor'],
          ana: <String>[],
        },
      }),
    ]);
    final on = {
      for (final b in await BuddyRepository().getBuddiesForDive('d1'))
        b.buddy.id: [for (final r in b.roles) r.id],
    };
    expect(on, {
      rui: ['instructor'],
      ana: ['buddy'],
    });

    final same = await h.preview([
      updateOp('dives', 'd1', {
        'buddy_roles': {
          ana: ['buddy'],
          rui: ['instructor'],
        },
      }),
    ]);
    expect(same.unchanged.single.id, 'd1');

    final refused = await h.preview([
      updateOp('dives', 'd1', {
        'buddy_roles': {
          rui: ['nobody'],
        },
      }),
    ]);
    expect(refused.items.single.block!.reason, BlockReason.unknownReference);
  });

  test(
    "a buddy takes a custom role of the dive's profile, not another's",
    () async {
      Future<void> role(String id, String diverId) => db
          .into(db.diveRoles)
          .insert(
            DiveRolesCompanion.insert(
              id: id,
              name: id,
              createdAt: kSeedTime,
              updatedAt: kSeedTime,
              diverId: Value(diverId),
            ),
          );
      await role('ours', kDiverA);
      await role('theirs', kDiverB);
      final rui = await make('buddies', {'name': 'Rui'});

      await h.run([
        updateOp('dives', 'd1', {
          'buddy_roles': {
            rui: ['ours', 'instructor'],
          },
        }),
      ]);
      final on = {
        for (final b in await BuddyRepository().getBuddiesForDive('d1'))
          b.buddy.id: [for (final r in b.roles) r.id],
      };
      expect(on[rui], unorderedEquals(['ours', 'instructor']));

      final refused = await h.preview([
        updateOp('dives', 'd1', {
          'buddy_roles': {
            rui: ['theirs'],
          },
        }),
      ]);
      expect(refused.items.single.block!.reason, BlockReason.unknownReference);
      expect(refused.items.single.block!.detail, contains('theirs'));
    },
  );

  test('moving a dive to a trip stretches the trip, listed', () async {
    final trip = await make('trips', {
      'name': 'Trip',
      'start_date': '2024-03-10',
      'end_date': '2024-03-12',
    });

    final plan = await h.preview([
      relate('d1', 'trip', [trip]),
    ]);
    expect(plan.items.single.alsoChanges, {'trips': 1});
    await h.apply(plan);

    final dive = (await h.one('dives', 'd1'))!;
    expect((dive['trip']! as Map)['id'], trip);
    expect((await h.one('trips', trip))!['end_date'], '2024-03-14');
  });

  group('dive center', () {
    Map<String, Object?> center(String id, Map<String, Object?> change) => {
      ...updateOp('dives', id, {}),
      'relations': {'center': change},
    };
    Future<Object?> centerOf(String id) async =>
        (await h.one('dives', id))!['dive_center'];

    test('is set, changed and cleared, and each is reverted', () async {
      final blue = await make('centers', {'name': 'Blue Water Divers'});
      final reef = await make('centers', {'name': 'Reef Divers'});

      final plan = await h.preview([
        center('d1', {
          'add': [blue],
        }),
      ]);
      expect(plan.items.single.block, isNull);
      expect(plan.items.single.relations['center']!.add, {blue});
      final set = await h.apply(plan);
      expect(await centerOf('d1'), {'id': blue, 'name': 'Blue Water Divers'});

      final changed = await h.run([
        center('d1', {
          'add': [reef],
        }),
      ]);
      expect((await centerOf('d1'))! as Map, containsPair('id', reef));

      final cleared = await h.run([
        center('d1', {
          'remove': [reef],
        }),
      ]);
      expect(await centerOf('d1'), isNull);

      await h.revert(cleared);
      expect((await centerOf('d1'))! as Map, containsPair('id', reef));
      await h.revert(changed);
      expect((await centerOf('d1'))! as Map, containsPair('id', blue));
      await h.revert(set);
      expect(await centerOf('d1'), isNull);
    });

    test('is set on a dive the agent made', () async {
      final blue = await make('centers', {'name': 'Blue Water Divers'});
      final dive = await make('dives', {'date_time': '2024-04-01T10:00:00Z'});

      await h.run([
        center(dive, {
          'set': [blue],
        }),
      ]);

      expect((await centerOf(dive))! as Map, containsPair('id', blue));
    });

    test('leaves the trip alone, and the trip leaves it alone', () async {
      final blue = await make('centers', {'name': 'Blue Water Divers'});
      final trip = await make('trips', {
        'name': 'Trip',
        'start_date': '2024-03-10',
        'end_date': '2024-03-20',
      });
      await h.run([
        relate('d1', 'trip', [trip]),
      ]);
      await h.run([
        relate('d1', 'center', [blue]),
      ]);
      var dive = (await h.one('dives', 'd1'))!;
      expect((dive['trip']! as Map)['id'], trip);

      await h.run([
        {
          ...updateOp('dives', 'd1', {}),
          'relations': {
            'trip': {
              'remove': [trip],
            },
          },
        },
      ]);
      dive = (await h.one('dives', 'd1'))!;
      expect(dive['trip'], isNull);
      expect((dive['dive_center']! as Map)['id'], blue);
    });

    test('restating the link changes nothing', () async {
      final blue = await make('centers', {'name': 'Blue Water Divers'});
      await h.run([
        relate('d1', 'center', [blue]),
      ]);

      final same = await h.preview([
        center('d1', {
          'set': [blue],
        }),
      ]);

      expect(same.unchanged.single.id, 'd1');
    });

    test(
      'an unknown center, one of another profile or two are refused',
      () async {
        final blue = await make('centers', {'name': 'Blue Water Divers'});
        final reef = await make('centers', {'name': 'Reef Divers'});
        final theirs = (await h.run([
          createOp('centers', {'name': 'Theirs'}, diver: kDiverB),
        ])).created.single.id;

        Future<BlockReason> reason(List<String> ids) async => (await h.preview([
          relate('d1', 'center', ids),
        ])).items.single.block!.reason;

        expect(await reason(['nope']), BlockReason.unknownReference);
        expect(await reason([theirs]), BlockReason.otherProfileReference);
        expect(await reason([blue, reef]), BlockReason.invalidValue);
      },
    );
  });
}
