import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/core/constants/profile_metrics.dart';
import 'package:submersion/core/database/database.dart' as db;
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/data/repositories/chart_preset_repository.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset.dart';
import 'package:submersion/features/dive_log/domain/chart_presets/chart_preset_switch.dart';

import '../../../../helpers/test_database.dart';

ChartPresetValues _values(Set<ChartPresetSwitch> on) => ChartPresetValues(
  switches: {for (final s in ChartPresetSwitch.values) s: on.contains(s)},
  rightAxisMetric: ProfileRightAxisMetric.temperature,
);

final _builtIn = _values({ChartPresetSwitch.ndl});

void main() {
  late db.AppDatabase d;
  late ChartPresetRepository repo;

  setUp(() async {
    await setUpTestDatabase();
    d = DatabaseService.instance.database;
    repo = ChartPresetRepository();
    for (final id in ['me', 'other']) {
      await d
          .into(d.divers)
          .insert(
            db.DiversCompanion(
              id: Value(id),
              name: Value(id),
              createdAt: const Value(1),
              updatedAt: const Value(1),
            ),
          );
    }
  });
  tearDown(tearDownTestDatabase);

  Future<List<ChartPreset>> mine() => repo.getAll('me', builtIn: _builtIn);

  Future<ChartPreset> add(String name, {String? afterId}) => repo.create(
    diverId: 'me',
    name: name,
    values: _values({ChartPresetSwitch.temperature}),
    afterId: afterId,
  );

  Future<List<db.SyncRecord>> pending(String id) =>
      (d.select(d.syncRecords)..where((t) => t.recordId.equals(id))).get();

  test('create appends at the end of that diver\'s list', () async {
    await add('A');
    await add('B');
    await repo.create(diverId: 'other', name: 'Theirs', values: _builtIn);
    await add('C');

    final list = await mine();

    expect(list.map((p) => p.name), ['A', 'B', 'C']);
    expect(list.map((p) => p.sortOrder), [0, 1, 2]);
  });

  test('create keeps the values and the rule', () async {
    const rule = ChartPresetRule(
      modes: {DiveMode.ccr},
      helium: HeliumCondition.withHelium,
      deco: DecoCondition.deco,
    );
    final created = await repo.create(
      diverId: 'me',
      name: 'Tech CCR',
      values: _values({ChartPresetSwitch.ppO2, ChartPresetSwitch.gf}),
      rule: rule,
    );

    final read = (await mine()).single;

    expect(read.id, created.id);
    expect(read.name, 'Tech CCR');
    expect(read.rule, rule);
    expect(
      read.values,
      _values({ChartPresetSwitch.ppO2, ChartPresetSwitch.gf}),
    );
    expect(created.values, read.values);
  });

  test('create after a preset lands directly after it', () async {
    final a = await add('A');
    await add('B');

    final copy = await add('A copy', afterId: a.id);

    final list = await mine();
    expect(list.map((p) => p.name), ['A', 'A copy', 'B']);
    expect(list.map((p) => p.sortOrder), [0, 1, 2]);
    expect(copy.sortOrder, 1);
  });

  test('every write stamps the row\'s clock and marks it pending', () async {
    final a = await add('A');

    final row = await (d.select(
      d.chartPresets,
    )..where((t) => t.id.equals(a.id))).getSingle();
    expect(row.hlc, isNotNull);
    expect((await pending(a.id)).single.entityType, 'chartPresets');
  });

  test('rename and updateConfig change the row', () async {
    final a = await add('A');

    await repo.rename(a.id, 'Renamed');
    await repo.updateConfig(
      a.id,
      _values({ChartPresetSwitch.cns}),
      const ChartPresetRule(modes: {DiveMode.oc}),
    );

    final read = (await mine()).single;
    expect(read.name, 'Renamed');
    expect(read.values, _values({ChartPresetSwitch.cns}));
    expect(read.rule, const ChartPresetRule(modes: {DiveMode.oc}));
  });

  test('updateConfig keeps the keys this build does not know', () async {
    await d
        .into(d.chartPresets)
        .insert(
          const db.ChartPresetsCompanion(
            id: Value('future'),
            diverId: Value('me'),
            name: Value('From a newer build'),
            config: Value(
              '{"v":1,"values":{"futureLine":true},"future":7,"rule":{}}',
            ),
            createdAt: Value(1),
            updatedAt: Value(1),
          ),
        );
    final read = (await mine()).single;

    await repo.updateConfig(
      read.id,
      read.values.withSwitch(ChartPresetSwitch.sac, true),
      read.rule,
      raw: read.rawConfig,
    );

    final row = await d.select(d.chartPresets).getSingle();
    final json = jsonDecode(row.config) as Map<String, dynamic>;
    expect(json['future'], 7);
    expect((json['values'] as Map)['futureLine'], isTrue);
    expect((json['values'] as Map)['sac'], isTrue);
  });

  test('a write to a preset that is gone records nothing pending', () async {
    await repo.rename('gone', 'New name');
    await repo.updateConfig('gone', _builtIn, ChartPresetRule.none);

    expect(await pending('gone'), isEmpty);
  });

  test('reorder writes the new order', () async {
    final a = await add('A');
    final b = await add('B');
    final c = await add('C');

    await repo.reorder('me', [c.id, a.id, b.id]);

    final list = await mine();
    expect(list.map((p) => p.name), ['C', 'A', 'B']);
    expect(list.map((p) => p.sortOrder), [0, 1, 2]);
  });

  test('reorder marks only the rows whose place changed', () async {
    final a = await add('A');
    final b = await add('B');
    final c = await add('C');
    await d.delete(d.syncRecords).go();

    await repo.reorder('me', [a.id, c.id, b.id]);

    expect(await pending(a.id), isEmpty);
    expect(await pending(b.id), hasLength(1));
    expect(await pending(c.id), hasLength(1));
  });

  test('reorder leaves another diver\'s presets alone', () async {
    final a = await add('A');
    final theirs = await repo.create(
      diverId: 'other',
      name: 'Theirs',
      values: _builtIn,
    );
    await d.delete(d.syncRecords).go();

    await repo.reorder('me', [theirs.id, a.id]);

    expect(await pending(theirs.id), isEmpty);
    final row = await (d.select(
      d.chartPresets,
    )..where((t) => t.id.equals(theirs.id))).getSingle();
    expect(row.sortOrder, 0);
  });

  test('delete removes the row and logs a tombstone', () async {
    final a = await add('A');

    await repo.delete(a.id);

    expect(await mine(), isEmpty);
    final tombstones = await (d.select(
      d.deletionLog,
    )..where((t) => t.recordId.equals(a.id))).get();
    expect(tombstones.single.entityType, 'chartPresets');
  });

  test('restore puts a deleted preset back where it was', () async {
    await add('A');
    final b = await repo.create(
      diverId: 'me',
      name: 'B',
      values: _values({ChartPresetSwitch.gf}),
      rule: const ChartPresetRule(deco: DecoCondition.deco),
    );
    await add('C');
    final before = (await mine())[1];
    await repo.delete(b.id);

    await repo.restore(before);

    final list = await mine();
    expect(list.map((p) => p.name), ['A', 'B', 'C']);
    expect(list[1].id, b.id);
    expect(list[1].values, _values({ChartPresetSwitch.gf}));
    expect(list[1].rule, const ChartPresetRule(deco: DecoCondition.deco));
    final tombstones = await (d.select(
      d.deletionLog,
    )..where((t) => t.recordId.equals(b.id))).get();
    expect(tombstones, isEmpty);
  });

  test('a row whose config cannot be read still lists', () async {
    await d
        .into(d.chartPresets)
        .insert(
          const db.ChartPresetsCompanion(
            id: Value('broken'),
            diverId: Value('me'),
            name: Value('Broken'),
            config: Value('not json'),
            createdAt: Value(1),
            updatedAt: Value(1),
          ),
        );

    final read = (await mine()).single;

    expect(read.name, 'Broken');
    expect(read.values, _builtIn);
    expect(read.rule, ChartPresetRule.none);
  });

  test('rows of equal order list by name', () async {
    for (final name in ['b', 'a']) {
      await d
          .into(d.chartPresets)
          .insert(
            db.ChartPresetsCompanion(
              id: Value(name),
              diverId: const Value('me'),
              name: Value(name),
              config: const Value('{}'),
              createdAt: const Value(1),
              updatedAt: const Value(1),
            ),
          );
    }

    expect((await mine()).map((p) => p.name), ['a', 'b']);
  });

  test('the change stream fires on a write', () async {
    final fired = expectLater(repo.watchChartPresetsChanges(), emits(anything));

    await add('A');

    await fired;
  });
}
