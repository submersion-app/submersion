import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' hide EquipmentSet;
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_set_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_share_repository.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_set.dart';

import '../../../../helpers/test_database.dart';

/// Applying a set skips a member another profile owns and no longer shares
/// with the dive's diver (issue #2046); everything else applies as before.
void main() {
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    for (final id in ['me', 'wife']) {
      await db.customStatement(
        'INSERT INTO divers (id, name, created_at, updated_at) '
        "VALUES ('$id', '$id', 0, 0)",
      );
    }
    for (final (id, owner) in [
      ('mine', "'me'"),
      ('shared', "'wife'"),
      ('unshared', "'wife'"),
      ('ownerless', 'NULL'),
    ]) {
      await db.customStatement(
        'INSERT INTO equipment (id, name, type, created_at, updated_at, '
        "diver_id) VALUES ('$id', '$id', 'bcd', 0, 0, $owner)",
      );
    }
    await EquipmentShareRepository().shareMany(
      equipmentIds: ['shared'],
      diverIds: ['me'],
      actingDiverId: 'wife',
    );
  });

  tearDown(tearDownTestDatabase);

  test('drops only members another profile owns and does not share', () async {
    final ids = await EquipmentRepository().usableSetMemberIds([
      'unshared',
      'shared',
      'missing',
      'ownerless',
      'mine',
    ], 'me');
    expect(ids, ['shared', 'missing', 'ownerless', 'mine']);
  });

  test('drops a member that is only on the wishlist (#2025)', () async {
    await db.customStatement(
      'INSERT INTO equipment (id, name, type, created_at, updated_at, '
      "diver_id, status, is_active) VALUES ('wish', 'wish', 'bcd', 0, 0, "
      "'me', 'wanted', 0)",
    );

    final ids = await EquipmentRepository().usableSetMemberIds([
      'mine',
      'wish',
    ], 'me');
    expect(ids, ['mine']);
  });

  test('drops a member not owned unless it is in the kit (#3326)', () async {
    await db.customStatement(
      'INSERT INTO equipment (id, name, type, created_at, updated_at, '
      "diver_id, status, is_active) VALUES ('rent', 'rent', 'bcd', 0, 0, "
      "'me', 'rental', 0), ('kept', 'kept', 'bcd', 0, 0, "
      "'me', 'rental', 1)",
    );

    final ids = await EquipmentRepository().usableSetMemberIds([
      'mine',
      'rent',
      'kept',
    ], 'me');
    expect(ids, ['mine', 'kept']);
  });

  test(
    'a set holds a member switched out of the kit and back (#3326)',
    () async {
      final gear = EquipmentRepository();
      final sets = EquipmentSetRepository();
      await db.customStatement(
        'INSERT INTO equipment (id, name, type, created_at, updated_at, '
        "diver_id, status, is_active) VALUES ('kept', 'kept', 'drysuit', 0, 0, "
        "'me', 'rental', 1)",
      );
      final set = await sets.createSet(
        EquipmentSet(
          id: '',
          diverId: 'me',
          name: 'Cold water',
          equipmentIds: const ['mine', 'kept'],
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      );

      for (final kept in [false, true]) {
        final item = await gear.getEquipmentById('kept');
        await gear.updateEquipment(item!.copyWith(isActive: kept));

        final held = await sets.getEquipmentIdsInSet(set.id);
        expect(held.toSet(), {'mine', 'kept'});
        expect((await gear.usableSetMemberIds(held, 'me')).toSet(), {
          'mine',
          if (kept) 'kept',
        });
      }
    },
  );
}
