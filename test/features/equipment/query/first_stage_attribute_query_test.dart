import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/query/compiler/query_compiler.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/dive_log/query/dive_filter_query.dart';
import 'package:submersion/features/equipment/domain/models/equipment_attr_condition.dart';
import 'package:submersion/features/equipment/domain/models/equipment_default_view.dart';
import 'package:submersion/features/equipment/domain/models/equipment_filter_state.dart';
import 'package:submersion/features/equipment/query/equipment_filter_query.dart';

import '../../../helpers/test_database.dart';

/// A regulator set is filtered by its first stage's connection, thread and
/// ports, never by a copy of its own (issue #5807).
void main() {
  late AppDatabase db;
  const now = 1735689600000;

  Future<void> item(
    String id,
    EquipmentType type, [
    Map<String, Object> attrs = const {},
  ]) async {
    await db
        .into(db.equipment)
        .insert(
          EquipmentCompanion.insert(
            id: id,
            name: id,
            type: type.name,
            createdAt: now,
            updatedAt: now,
          ),
        );
    for (final MapEntry(:key, :value) in attrs.entries) {
      await db
          .into(db.equipmentAttributes)
          .insert(
            EquipmentAttributesCompanion.insert(
              id: 'attr_${id}_$key',
              equipmentId: id,
              attrKey: key,
              valueText: Value(value is String ? value : null),
              valueNum: Value(value is num ? value.toDouble() : null),
              createdAt: now,
              updatedAt: now,
            ),
          );
    }
  }

  Future<void> part(String set, String component) => db
      .into(db.equipmentComponents)
      .insert(
        EquipmentComponentsCompanion.insert(
          id: 'c-$set-$component',
          parentEquipmentId: set,
          componentEquipmentId: component,
          createdAt: now,
          updatedAt: now,
        ),
      );

  Future<void> dive(String id, String gear) async {
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: id,
            diveDateTime: now,
            createdAt: now,
            updatedAt: now,
          ),
        );
    await db
        .into(db.diveEquipment)
        .insert(DiveEquipmentCompanion.insert(diveId: id, equipmentId: gear));
  }

  setUp(() async {
    db = await setUpTestDatabase();
    // Not a set: a plain DIN regulator, and one with a second stage only.
    await item('plain', EquipmentType.regulator, {
      'connection': 'din',
      'lp_ports': 4,
    });
    await item('octo', EquipmentType.regulator, {'connection': 'din'});
    await item('second', EquipmentType.secondStage);
    await part('octo', 'second');
    // A set with a DIN first stage and nothing of its own.
    await item('dinSet', EquipmentType.regulator, {'dry_weight_kg': 1.2});
    await item('dinStage', EquipmentType.firstStage, {
      'connection': 'din',
      'din_thread': 'm26x2',
      'lp_ports': 5,
      'dry_weight_kg': 0.7,
    });
    await part('dinSet', 'dinStage');
    // Sets whose own leftover says DIN: one stage is yoke, one says nothing.
    await item('yokeSet', EquipmentType.regulator, {'connection': 'din'});
    await item('yokeStage', EquipmentType.firstStage, {'connection': 'yoke'});
    await part('yokeSet', 'yokeStage');
    await item('blankSet', EquipmentType.regulator, {'connection': 'din'});
    await item('blankStage', EquipmentType.firstStage);
    await part('blankSet', 'blankStage');
    await item('suit', EquipmentType.wetsuit, {'thickness_mm': 5});
  });
  tearDown(tearDownTestDatabase);

  EquipmentAttrCondition regulator(
    String key, {
    Set<String> choices = const {},
    double? min,
    double? max,
  }) => EquipmentAttrCondition(
    types: const {EquipmentType.regulator},
    key: key,
    choices: choices,
    min: min,
    max: max,
  );

  Future<Set<String>> run(CompiledQuery q) async {
    final rows = await db
        .customSelect(
          q.idSubquery(),
          variables: [for (final p in q.params) Variable(p)],
        )
        .get();
    return rows.map((r) => r.read<String>('id')).toSet();
  }

  Future<Set<String>> items(EquipmentAttrCondition c) => run(
    compileEquipmentFilter(
      EquipmentFilterState(attrConditions: [c]),
      defaultStatuses: factoryDefaultEquipmentStatuses,
    ),
  );

  test(
    'a connection is the first stage\'s, not a leftover of the set\'s',
    () async {
      expect(await items(regulator('connection', choices: {'din'})), {
        'plain',
        'octo',
        'dinSet',
      });
      expect(await items(regulator('connection', choices: {'yoke'})), {
        'yokeSet',
      });
    },
  );

  test(
    'a DIN thread and a port count find the set through its stage',
    () async {
      expect(await items(regulator('din_thread', choices: {'m26x2'})), {
        'dinSet',
      });
      expect(await items(regulator('lp_ports', min: 4)), {'plain', 'dinSet'});
      expect(await items(regulator('lp_ports', min: 5)), {'dinSet'});
    },
  );

  test('a set with two first stages is found by either', () async {
    await part('dinSet', 'yokeStage');
    expect(
      await items(regulator('connection', choices: {'din'})),
      contains('dinSet'),
    );
    expect(
      await items(regulator('connection', choices: {'yoke'})),
      contains('dinSet'),
    );
  });

  test('what is not the first stage\'s stays the set\'s own', () async {
    expect(await items(regulator('dry_weight_kg', min: 1)), {'dinSet'});
    expect(await items(regulator('dry_weight_kg', max: 0.9)), isEmpty);
  });

  test('a first stage in a BCD does not lend it its connection', () async {
    await item('bcd', EquipmentType.bcd);
    await part('bcd', 'dinStage');
    expect(
      await items(
        const EquipmentAttrCondition(key: 'connection', choices: {'din'}),
      ),
      {'plain', 'octo', 'dinSet', 'dinStage'},
    );
  });

  test('a custom field named like a first stage field stays the item\'s '
      'own', () async {
    await db
        .into(db.equipmentAttributes)
        .insert(
          EquipmentAttributesCompanion.insert(
            id: 'custom',
            equipmentId: 'blankStage',
            attrKey: 'connection',
            isCustom: const Value(true),
            valueText: const Value('yoke'),
            createdAt: now,
            updatedAt: now,
          ),
        );
    expect(await items(regulator('connection', choices: {'yoke'})), {
      'yokeSet',
    });
  });

  test('another type\'s attributes filter as before', () async {
    expect(await items(EquipmentAttrCondition.suitThickness(min: 5)), {'suit'});
  });

  group('the dive log', () {
    final din = DiveFilterState(
      equipmentAttrConditions: [
        regulator('connection', choices: {'din'}),
      ],
    );

    test('finds a dive by the set alone', () async {
      await dive('onSet', 'dinSet');
      await dive('onYoke', 'yokeSet');
      expect(await run(compileDiveFilter(din)), {'onSet'});
    });

    test('refreshes when a set\'s parts change', () {
      expect(
        compileDiveFilter(din).tablesTouched,
        containsAll([
          'equipment',
          'equipment_attributes',
          'equipment_components',
        ]),
      );
    });

    test('reads attributes and parts through their indexes', () async {
      final q = compileDiveFilter(din, rootAlias: 'd');
      final plan = await db
          .customSelect(
            'EXPLAIN QUERY PLAN SELECT d.id FROM dives d WHERE ${q.where}',
            variables: [for (final p in q.params) Variable(p)],
          )
          .get();
      final lines = plan.map((r) => r.read<String>('detail')).toList();
      // The dives themselves, and the short id list the join builds for one
      // item, are the only things read end to end.
      final aliases = RegExp(
        r'FROM (\w+) (\w+)|JOIN (\w+) (\w+)',
      ).allMatches(q.where).map((m) => m.group(2) ?? m.group(4)!).toSet();
      final scans = lines.where(
        (l) => l.startsWith('SCAN') && aliases.contains(l.split(' ')[1]),
      );
      expect(scans, isEmpty, reason: '${q.where}\n${lines.join('\n')}');
      expect(
        lines,
        contains(startsWith('SEARCH ec ')),
        reason: lines.join('\n'),
      );
    });
  });
}
