import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';

import '../../../../helpers/test_database.dart';
import '../records/record_harness.dart';
import 'child_write_harness.dart';

/// The details of the place itself that dives take from their site (issue
/// #5778): the ways in and out, the altitude and the site's own dive types.
void main() {
  late AppDatabase db;
  late ChildWriteHarness h;
  late String site;

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    h = ChildWriteHarness(db);
    await h.seed();
    final made = await h.run([
      createOp('sites', {'name': 'Blue Hole'}),
    ]);
    site = made.created.single.id;
  });
  tearDown(() => tearDownTestDatabase());

  Future<Map<String, Object?>> read() async => (await h.one('sites', site))!;

  Future<PlanBlock?> blockOf(Map<String, Object?> fields) async =>
      (await h.preview([updateOp('sites', site, fields)])).items.single.block;

  test('entry methods are stored in the app\'s order and cleared', () async {
    await h.run([
      updateOp('sites', site, {
        'entry_methods': ['boat', 'shore'],
      }),
    ]);
    expect((await read())['entry_methods'], ['shore', 'boat']);

    await h.run([
      updateOp('sites', site, {'entry_methods': <String>[]}),
    ]);
    expect((await read())['entry_methods'], isEmpty);
  });

  test('exit methods are written apart from the entry methods', () async {
    await h.run([
      updateOp('sites', site, {
        'entry_methods': ['shore'],
      }),
    ]);

    await h.run([
      updateOp('sites', site, {
        'exit_methods': ['ladder'],
      }),
    ]);

    final doc = await read();
    expect(doc['entry_methods'], ['shore']);
    expect(doc['exit_methods'], ['ladder']);
  });

  test('a method the app does not know is refused', () async {
    final block = await blockOf({
      'entry_methods': ['teleport'],
    });
    expect(block?.reason, BlockReason.invalidValue);
  });

  test('altitude is written and cleared', () async {
    await h.run([
      updateOp('sites', site, {'altitude_m': 1200}),
    ]);
    expect((await read())['altitude_m'], 1200);

    await h.run([
      updateOp('sites', site, {'altitude_m': null}),
    ]);
    expect((await read())['altitude_m'], isNull);
  });

  test('altitude runs from sea level to 6000 m', () async {
    for (final refused in [-1, 6001]) {
      final block = await blockOf({'altitude_m': refused});
      expect(block?.reason, BlockReason.invalidValue, reason: '$refused');
    }
    for (final taken in [0, 6000]) {
      expect(await blockOf({'altitude_m': taken}), isNull, reason: '$taken');
    }
  });

  test('a new site takes all three', () async {
    final made = await h.run([
      createOp('sites', {
        'name': 'Lake Titicaca',
        'entry_methods': ['shore'],
        'exit_methods': ['ladder'],
        'altitude_m': 3812,
      }),
    ]);

    final doc = (await h.one('sites', made.created.single.id))!;
    expect(doc['entry_methods'], ['shore']);
    expect(doc['exit_methods'], ['ladder']);
    expect(doc['altitude_m'], 3812);
  });

  test('a revert puts all three back', () async {
    await h.run([
      updateOp('sites', site, {
        'entry_methods': ['shore'],
        'exit_methods': ['ladder'],
        'altitude_m': 100,
      }),
    ]);
    final change = await h.run([
      updateOp('sites', site, {
        'entry_methods': ['boat'],
        'exit_methods': <String>[],
        'altitude_m': null,
      }),
    ]);

    await h.revert(change);

    final doc = await read();
    expect(doc['entry_methods'], ['shore']);
    expect(doc['exit_methods'], ['ladder']);
    expect(doc['altitude_m'], 100);
  });

  group('dive_type_ids', () {
    Future<String> diveType(String name, String diver) async => (await h.run([
      createOp('dive_types', {'name': name}, diver: diver),
    ])).created.single.id;

    test('a list, an empty list and null are three answers', () async {
      await h.run([
        updateOp('sites', site, {
          'dive_type_ids': ['wreck', 'deep'],
        }),
      ]);
      expect((await read())['dive_type_ids'], ['wreck', 'deep']);

      await h.run([
        updateOp('sites', site, {'dive_type_ids': <String>[]}),
      ]);
      expect((await read())['dive_type_ids'], isEmpty);

      await h.run([
        updateOp('sites', site, {'dive_type_ids': null}),
      ]);
      expect((await read())['dive_type_ids'], isNull);
    });

    test('an id nothing has is refused', () async {
      final block = await blockOf({
        'dive_type_ids': ['wreck', 'no-such-type'],
      });
      expect(block?.reason, BlockReason.unknownReference);
      expect(block?.detail, contains('no-such-type'));
    });

    test('another profile\'s own type is refused', () async {
      final theirs = await diveType('Muck', kDiverB);
      final block = await blockOf({
        'dive_type_ids': [theirs],
      });
      expect(block?.reason, BlockReason.otherProfileReference);
    });

    // The editor keeps an id this profile cannot see, such as another
    // library member's own type.
    test('a type already on the site may stay unseen', () async {
      final theirs = await diveType('Muck', kDiverB);
      await db.customStatement(
        'UPDATE dive_sites SET dive_type_ids = ? WHERE id = ?',
        ['["$theirs"]', site],
      );

      await h.run([
        updateOp('sites', site, {
          'dive_type_ids': [theirs, 'wreck'],
        }),
      ]);

      expect((await read())['dive_type_ids'], [theirs, 'wreck']);
    });

    // Only its owner can drop a type this profile cannot see, as in the
    // editor; following the site's types still clears the whole list.
    test('a list that drops an unseen type is refused', () async {
      final theirs = await diveType('Muck', kDiverB);
      await db.customStatement(
        'UPDATE dive_sites SET dive_type_ids = ? WHERE id = ?',
        ['["$theirs","deep"]', site],
      );

      for (final ids in [
        ['wreck'],
        <String>[],
      ]) {
        final block = await blockOf({'dive_type_ids': ids});
        expect(block?.reason, BlockReason.notPermitted, reason: '$ids');
        expect(block?.detail, contains(theirs));
        expect(block?.detail, isNot(contains('deep')));
      }
      expect(await blockOf({'dive_type_ids': null}), isNull);
      expect(
        await blockOf({
          'dive_type_ids': [theirs],
        }),
        isNull,
      );
    });

    // Another library member's own type may have no row on this device.
    test('a library site keeps a type this device does not have', () async {
      Future<void> store(String? library) => db.customStatement(
        'UPDATE dive_sites SET dive_type_ids = ?, shared_library_id = ? '
        'WHERE id = ?',
        ['["elsewhere"]', library, site],
      );

      await store('lib-1');
      final block = await blockOf({
        'dive_type_ids': ['wreck'],
      });
      expect(block?.reason, BlockReason.notPermitted);
      expect(block?.detail, contains('elsewhere'));

      // On a site of its own, an id nothing has is a deleted type's.
      await store(null);
      expect(
        await blockOf({
          'dive_type_ids': ['wreck'],
        }),
        isNull,
      );
    });

    // A library site has no owner, so the profile active in the app edits it.
    test('a library site lets a profile drop a type of its own', () async {
      final mine = await diveType('Night muck', kDiverA);
      await db
          .into(db.sharedLibraryMemberships)
          .insert(
            SharedLibraryMembershipsCompanion.insert(
              id: '$kDiverA:lib-1',
              diverId: kDiverA,
              libraryId: 'lib-1',
              memberId: 'member-1',
              displayName: 'A',
              libraryName: 'Club',
              backendKind: 's3',
              createdAt: kSeedTime,
              updatedAt: kSeedTime,
            ),
          );
      await db.customStatement(
        "UPDATE dive_sites SET dive_type_ids = ?, diver_id = NULL, "
        "shared_library_id = 'lib-1' WHERE id = ?",
        ['["$mine","deep"]', site],
      );

      expect(
        await blockOf({
          'dive_type_ids': ['deep'],
        }),
        isNull,
      );
    });

    // The site editor offers a profile its own types on a site another
    // profile shares, and lets it take them off again.
    test('a shared site takes and drops the active profile\'s type', () async {
      final mine = await diveType('Night muck', kDiverA);
      final theirs = (await h.run([
        createOp('sites', {
          'name': 'Karpata',
          'is_shared': true,
        }, diver: kDiverB),
      ])).created.single.id;

      final plan = await h.preview([
        updateOp('sites', theirs, {
          'dive_type_ids': [mine, 'wreck'],
        }),
      ]);
      expect(plan.items.single.block, isNull);
      expect(plan.items.single.names[mine], 'Night muck');
      await h.apply(plan);

      final dropped = await h.preview([
        updateOp('sites', theirs, {
          'dive_type_ids': ['wreck'],
        }),
      ]);
      expect(dropped.items.single.block, isNull);
      expect(dropped.items.single.names[mine], 'Night muck');
    });

    test('a plan names the types it adds', () async {
      final mine = await diveType('Night muck', kDiverA);
      final plan = await h.preview([
        updateOp('sites', site, {
          'dive_type_ids': [mine],
        }),
      ]);
      expect(plan.items.single.names[mine], 'Night muck');
    });

    test('a type the same set deletes is refused', () async {
      final mine = await diveType('Night muck', kDiverA);
      final plan = await h.preview([
        updateOp('sites', site, {
          'dive_type_ids': [mine],
        }),
        deleteOp('dive_types', mine),
      ]);
      expect(plan.items.first.block?.reason, BlockReason.referenceDeleted);
    });
  });
}
