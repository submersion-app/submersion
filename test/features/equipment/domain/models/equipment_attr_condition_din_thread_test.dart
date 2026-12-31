import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/models/equipment_attr_condition.dart';
import 'package:submersion/features/insights/data/dive_filter_sql.dart';

import '../../../../helpers/test_database.dart';

/// A DIN thread condition matches only gear with a DIN connection (issue
/// #5808): a thread synced from an app that predates the rule can sit on a
/// yoke regulator, and it means nothing there.
void main() {
  const m26 = EquipmentAttrCondition(
    key: 'din_thread',
    choices: {'m26x2'},
    types: {EquipmentType.regulator},
  );

  group('matches', () {
    EquipmentItem regulator(String? connection) => EquipmentItem(
      id: 'r',
      name: 'r',
      type: EquipmentType.regulator,
      attributes: [
        if (connection != null)
          EquipmentAttribute.curated(
            equipmentId: 'r',
            key: 'connection',
            valueText: connection,
          ),
        EquipmentAttribute.curated(
          equipmentId: 'r',
          key: 'din_thread',
          valueText: 'm26x2',
        ),
      ],
    );

    test('a thread under a DIN connection matches', () {
      expect(m26.matches(regulator('din')), isTrue);
    });

    test('a stale thread under a yoke connection does not match', () {
      expect(m26.matches(regulator('yoke')), isFalse);
    });

    test('a thread with no connection does not match', () {
      expect(m26.matches(regulator(null)), isFalse);
    });
  });

  group('the dive filter', () {
    late AppDatabase db;
    final now = DateTime(2026, 6, 1).millisecondsSinceEpoch;

    setUp(() async {
      db = await setUpTestDatabase();
    });
    tearDown(tearDownTestDatabase);

    Future<void> diveWithRegulator(String id, String connection) async {
      await db
          .into(db.dives)
          .insert(
            DivesCompanion(
              id: Value(id),
              diveDateTime: Value(now),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );
      await db
          .into(db.equipment)
          .insert(
            EquipmentCompanion(
              id: Value('reg-$id'),
              name: Value('reg-$id'),
              type: Value(EquipmentType.regulator.name),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );
      for (final (key, text) in [
        ('connection', connection),
        ('din_thread', 'm26x2'),
      ]) {
        await db
            .into(db.equipmentAttributes)
            .insert(
              EquipmentAttributesCompanion(
                id: Value('attr_reg-${id}_$key'),
                equipmentId: Value('reg-$id'),
                attrKey: Value(key),
                isCustom: const Value(false),
                valueText: Value(text),
                createdAt: Value(now),
                updatedAt: Value(now),
              ),
            );
      }
      await db
          .into(db.diveEquipment)
          .insert(
            DiveEquipmentCompanion(
              diveId: Value(id),
              equipmentId: Value('reg-$id'),
            ),
          );
    }

    test('matches the DIN regulator and not the stale yoke one', () async {
      await diveWithRegulator('din-dive', 'din');
      await diveWithRegulator('yoke-dive', 'yoke');

      final f = buildFilteredDiveIdSubquery(
        const DiveFilterState(equipmentAttrConditions: [m26]),
      );
      final rows = await db
          .customSelect(
            f.subquery,
            variables: [for (final v in f.params) Variable<Object>(v!)],
          )
          .get();

      expect(rows.map((r) => r.read<String>('id')).toSet(), {'din-dive'});
    });
  });
}
