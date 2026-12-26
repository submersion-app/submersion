import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/agent_access/data/writes/families/equipment_passport_rules.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';

import '../../../../helpers/test_database.dart';

/// A tag id held by gear the diver does not own is free to give to another
/// item, as one held by wishlist gear is (issue #3326).
void main() {
  late AppDatabase db;
  const passport = '3f2b8c1e-5d4a-4c6b-9e7f-0a1b2c3d4e5f';

  setUp(() async {
    db = await setUpTestDatabase();
    for (final id in ['me', 'them']) {
      await db.customStatement(
        'INSERT INTO divers (id, name, created_at, updated_at) '
        "VALUES ('$id', '$id', 1, 1)",
      );
    }
  });
  tearDown(tearDownTestDatabase);

  Future<void> holder(
    String id,
    String owner,
    String status, {
    bool isActive = true,
  }) async {
    await db
        .into(db.equipment)
        .insert(
          EquipmentCompanion.insert(
            id: id,
            name: id,
            type: 'tank',
            diverId: Value(owner),
            status: Value(status),
            isActive: Value(isActive),
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    await db
        .into(db.equipmentAttributes)
        .insert(
          EquipmentAttributesCompanion.insert(
            id: '$id-tag',
            equipmentId: id,
            attrKey: EquipmentAttrKeys.passportId,
            valueText: const Value(passport),
            createdAt: 1,
            updatedAt: 1,
          ),
        );
  }

  test('counts only the diver\'s own out-of-kit holders', () async {
    await holder('rental', 'me', 'rental', isActive: false);
    await holder('kept-rental', 'me', 'rental');
    // isActive left true, as an import may, so only the status says it.
    await holder('wish', 'me', 'wanted');
    await holder('fitted', 'me', 'active');
    await holder('hers', 'them', 'rental', isActive: false);

    expect(await passportTouched('new', passport, null, 'me'), {
      'equipment': 2,
    });
    expect(await passportTouched('new', passport, null, null), {
      'equipment': 3,
    });
  });
}
