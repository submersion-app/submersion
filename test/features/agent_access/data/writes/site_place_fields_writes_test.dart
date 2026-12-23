import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';

import '../../../../helpers/test_database.dart';
import 'child_write_harness.dart';

/// The details of the place itself that dives take from their site (issue
/// #5778): the ways in and out, and the altitude.
void main() {
  late ChildWriteHarness h;
  late String site;

  setUp(() async {
    final db = await setUpTestDatabase();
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
}
