import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/insights/data/repositories/insights_map_view_repository.dart';

import '../../../../helpers/test_database.dart';
import 'map_test_seed.dart';

/// A diver's saved views of the Insights map (issue #6431).
void main() {
  late AppDatabase db;
  late String me;
  late String other;
  late InsightsMapViewRepository repository;
  setUp(() async {
    db = await setUpTestDatabase();
    final seed = MapTestSeed(db);
    me = await seed.diver();
    other = await seed.diver(name: 'Other');
    repository = InsightsMapViewRepository();
  });
  tearDown(tearDownTestDatabase);

  /// The views waiting to be synced.
  Future<Set<String>> pending() async => {
    for (final r in await db.select(db.syncRecords).get())
      if (r.entityType == InsightsMapViewRepository.entity &&
          r.syncStatus == 'pending')
        r.recordId,
  };
  Future<void> settled() => db.delete(db.syncRecords).go();
  Future<InsightsMapViewRow> only() =>
      db.select(db.insightsMapViews).getSingle();

  test('a new view is stored and waits to be synced', () async {
    final id = await repository.create(
      diverId: me,
      name: 'Red Sea',
      config: '{"v":1}',
    );
    final row = await only();
    expect((row.id, row.diverId), (id, me));
    expect((row.name, row.config), ('Red Sea', '{"v":1}'));
    expect(row.createdAt, greaterThan(0));
    expect(row.updatedAt, row.createdAt);
    expect(row.hlc, isNotNull);
    expect(await pending(), {id});
  });

  test("lists the diver's own views by name, whatever their case", () async {
    for (final name in ['wrecks', 'Alps', 'reefs', 'Zebra', 'ÎLES', 'îlot']) {
      await repository.create(diverId: me, name: name, config: '{}');
    }
    await repository.create(diverId: other, name: 'Theirs', config: '{}');
    expect(
      [for (final v in await repository.getAll(me)) v.name],
      // Case is folded in any script, so these two sit together.
      ['Alps', 'reefs', 'wrecks', 'Zebra', 'ÎLES', 'îlot'],
    );
  });

  test('a rename leaves the setup byte for byte as it was', () async {
    // What a newer build wrote, in an order of its own.
    const config = '{"z": 1,  "layers":["sites"], "fromANewerBuild":{"x":1}}';
    final id = await repository.create(
      diverId: me,
      name: 'Before',
      config: config,
    );
    await settled();
    await repository.rename(id, 'After');
    final row = await only();
    expect(row.name, 'After');
    expect(row.config, config);
    expect(await pending(), {id});
  });

  test('replacing a setup keeps the view and its name', () async {
    final id = await repository.create(
      diverId: me,
      name: 'Reefs',
      config: '{"old":1}',
    );
    await settled();
    expect(await repository.replaceConfig(id, '{"new":1}'), isTrue);
    final row = await only();
    expect((row.id, row.name, row.config), (id, 'Reefs', '{"new":1}'));
    expect(await pending(), {id});
  });

  test('a deleted view is gone and its deletion waits to be synced', () async {
    final id = await repository.create(
      diverId: me,
      name: 'Reefs',
      config: '{}',
    );
    await repository.delete(id);
    expect(await repository.getAll(me), isEmpty);
    final log = await db.select(db.deletionLog).get();
    expect([
      for (final d in log) (d.entityType, d.recordId),
    ], contains((InsightsMapViewRepository.entity, id)));
  });

  test('writing to a view another device deleted marks nothing', () async {
    await repository.rename('gone', 'x');
    expect(await repository.replaceConfig('gone', '{}'), isFalse);
    expect(await pending(), isEmpty);
  });
}
