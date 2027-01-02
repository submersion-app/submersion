import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' hide Dive;
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/agent_access/data/records/record_repositories.dart';
import 'package:submersion/features/agent_access/data/writes/families/equipment_writes.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';

import '../../../../helpers/test_database.dart';
import '../records/record_harness.dart';
import 'child_write_harness.dart';

/// An agent reads and writes what gear sold for (issue #6254), under the
/// rules the editor has.
void main() {
  late AppDatabase db;
  late ChildWriteHarness h;

  Future<String> created(Map<String, Object?> fields) async => (await h.run([
    createOp('equipment', {
      'name': 'Apeks XTX50',
      'type': 'regulator',
      ...fields,
    }),
  ])).created.single.id;

  Future<Map<String, Object?>> doc(String id) async =>
      (await h.one('equipment', id))!;

  setUp(() async {
    db = await setUpTestDatabase();
    addTearDown(SyncCoordinator.reset);
    h = ChildWriteHarness(db);
    await h.seed();
    await db.customStatement(
      'INSERT INTO buddies (id, diver_id, name, created_at, updated_at) '
      "VALUES ('anna', '$kDiverA', 'Anna Berg', 0, 0)",
    );
  });
  tearDown(() => tearDownTestDatabase());

  const buyer = {'key': 'buyer', 'value_text': 'Anna Berg'};

  test('selling gear records its price, currency and buyer', () async {
    final id = await created({'purchase_currency': 'SEK'});
    await h.run([
      updateOp('equipment', id, {
        'status': 'sold',
        'sale_price': 250,
        'attributes': [buyer],
      }),
    ]);
    final item = await doc(id);
    expect(item['sale_price'], 250);
    expect(item['sale_currency'], 'SEK');
    expect(item['buyer_buddy_id'], isNull);
    expect(item['buyer_dive_center_id'], isNull);
    expect([
      for (final a in item['attributes']! as List) (a as Map)['value_text'],
    ], contains('Anna Berg'));
  });

  test('gear is created as sold with its price', () async {
    final id = await created({
      'status': 'sold',
      'sale_price': 90,
      'sale_currency': 'EUR',
    });
    final item = await doc(id);
    expect((item['sale_price'], item['sale_currency']), (90, 'EUR'));
  });

  test('a sale on gear not sold is refused', () async {
    final id = await created(const {});
    final plan = await h.preview([
      updateOp('equipment', id, {'sale_price': 250}),
    ]);
    expect(plan.applicable, isFalse);
    expect(plan.items.single.block!.detail, contains('sold'));
  });

  test('bringing gear back says it clears the sale', () async {
    final id = await created({'status': 'sold', 'sale_price': 90});
    await db.customStatement(
      "UPDATE equipment SET buyer_buddy_id = 'anna' WHERE id = ?",
      [id],
    );
    final plan = await h.preview([
      updateOp('equipment', id, {'status': 'active'}),
    ]);
    final fields = plan.items.single.fields;
    expect(fields['sale_price']!.newValue, isNull);
    expect(fields['sale_price']!.oldValue, 90);
    expect(fields.keys, containsAll(['sale_currency', 'buyer_buddy_id']));

    await h.apply(plan);
    final item = await doc(id);
    expect(item['sale_price'], isNull);
    expect(item['buyer_buddy_id'], isNull);
  });

  test('and names a dive centre it no longer sold to', () async {
    await db.customStatement(
      'INSERT INTO dive_centers (id, diver_id, name, created_at, updated_at) '
      "VALUES ('anchor', '$kDiverA', 'Anchor Dive', 0, 0)",
    );
    final id = await created({'status': 'sold'});
    await db.customStatement(
      "UPDATE equipment SET buyer_dive_center_id = 'anchor' WHERE id = ?",
      [id],
    );
    final plan = await h.preview([
      updateOp('equipment', id, {'status': 'active'}),
    ]);
    final center = plan.items.single.fields['buyer_dive_center_id']!;
    expect((center.oldValue, center.newValue), ('anchor', null));

    await h.apply(plan);
    expect((await doc(id))['buyer_dive_center_id'], isNull);
  });

  test('a buyer a sync left on gear not sold is not read', () async {
    final id = await created(const {});
    await db.customStatement(
      'INSERT INTO equipment_attributes (id, equipment_id, attr_key, '
      'is_custom, value_text, sort_order, created_at, updated_at) '
      "VALUES ('stray', ?, 'buyer', 0, 'Anna Berg', 0, 0, 0)",
      [id],
    );
    expect((await doc(id))['attributes'], isEmpty);
  });

  test('the note says a sale with its buyer lists the day too', () {
    final note = EquipmentWrites(RecordRepositories()).note;
    expect(note, contains('ownership_end_date'));
    expect(note, contains("that day's midnight in UTC"));
  });

  test('the day it sold is the same day in every time zone', () async {
    final day = DateTime(2026, 6, 15);
    for (final (what, ms) in [
      ('midnight in UTC, as the note asks', DateTime.utc(2026, 6, 15)),
      ('as a read lists it', day),
    ]) {
      final id = await created(const {});
      await h.run([
        updateOp('equipment', id, {
          'status': 'sold',
          'attributes': [
            buyer,
            {
              'key': 'ownership_end_date',
              'value_num': ms.millisecondsSinceEpoch,
            },
          ],
        }),
      ]);
      final item = await EquipmentRepository().getEquipmentById(id);
      expect(item!.ownershipEndDate, day, reason: what);
    }
  });

  test('an unrelated edit keeps the buyer link', () async {
    final id = await created({
      'status': 'sold',
      'attributes': [buyer],
    });
    await db.customStatement(
      "UPDATE equipment SET buyer_buddy_id = 'anna' WHERE id = ?",
      [id],
    );
    await h.run([
      updateOp('equipment', id, {'notes': 'Boxed'}),
    ]);
    expect((await doc(id))['buyer_buddy_id'], 'anna');
  });
}
