import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/fill_card_other_fills.dart';

import '../../../../helpers/fill_cards.dart';
import '../../../../helpers/test_database.dart';
import '../../../../helpers/write_after_read.dart';

/// The fills used off the logbook, changed on their own (issue #6093).
void main() {
  late AppDatabase db;
  late WriteAfterRead other;
  final gear = EquipmentRepository();

  setUp(() async {
    other = WriteAfterRead();
    db = await setUpInterceptedTestDatabase(other);
    await gear.createEquipment(fillCard(other: 1));
    await db.customStatement('DELETE FROM sync_records');
  });
  tearDown(tearDownTestDatabase);

  Future<List<String>> staged() async => [
    for (final row
        in await db
            .customSelect('SELECT record_id AS id FROM sync_records')
            .get())
      row.read<String>('id'),
  ];

  test('stores and stages that attribute alone', () async {
    await setOtherFillsUsed('c1', 3);
    final card = (await gear.getEquipmentById('c1'))!;
    expect(card.otherFillsUsed, 3);
    expect(card.fillCapacity, 8);
    expect(await staged(), [
      card.attributes.firstWhere((a) => a.key == 'other_fills_used').id,
    ]);
  });

  test('an edit synced in meanwhile survives', () async {
    final expires = DateTime(2027, 3, 12).millisecondsSinceEpoch;
    other.arm(
      after: (sql, _) => sql.contains('"equipment_attributes"'),
      writes: [
        "UPDATE equipment_attributes SET value_num = 10 "
            "WHERE attr_key = 'fill_capacity'",
        'INSERT INTO equipment_attributes (id, equipment_id, attr_key, '
            'value_num, created_at, updated_at) '
            "VALUES ('synced', 'c1', 'expires_on', $expires, 0, 0)",
      ],
    );
    await setOtherFillsUsed('c1', 3);
    // The other writer always gets its turn, here or in the gap it found.
    await db.customSelect('SELECT 1 FROM "equipment_attributes"').get();

    final card = (await gear.getEquipmentById('c1'))!;
    expect(card.otherFillsUsed, 3);
    expect(card.fillCapacity, 10);
    expect(card.fillCardExpiresOn, isNotNull);
  });

  test('a first count, the same count and a card that is gone', () async {
    await gear.createEquipment(fillCard(id: 'c2'));
    await setOtherFillsUsed('c2', 2);
    expect((await gear.getEquipmentById('c2'))!.otherFillsUsed, 2);

    await db.customStatement('DELETE FROM sync_records');
    await setOtherFillsUsed('c2', 2);
    await setOtherFillsUsed('gone', 2);
    expect(await staged(), isEmpty);
  });
}
