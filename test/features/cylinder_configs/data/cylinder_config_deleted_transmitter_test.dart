import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart' hide CylinderConfigItem;
import 'package:submersion/features/cylinder_configs/data/repositories/cylinder_config_repository.dart';
import 'package:submersion/features/cylinder_configs/domain/entities/cylinder_config_item.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';

import '../../../helpers/test_database.dart';

/// Deleting the Transmitter item a configuration's cylinder names (issue
/// #5323) clears the link and stages the cylinder: ON DELETE SET NULL
/// would clear it too, but moves no clock and stages nothing, so a peer
/// would keep naming the deleted item.
void main() {
  late AppDatabase db;
  final now = DateTime.utc(2026, 12, 1);

  setUp(() async {
    db = await setUpTestDatabase();
    await db
        .into(db.divers)
        .insert(
          DiversCompanion.insert(
            id: 'diver-1',
            name: 'Alex',
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    await db
        .into(db.equipment)
        .insert(
          EquipmentCompanion.insert(
            id: 'gps',
            name: 'Swift GPS',
            type: 'transmitter',
            createdAt: 1,
            updatedAt: 1,
            diverId: const Value('diver-1'),
          ),
        );
  });
  tearDown(tearDownTestDatabase);

  test('the cylinder drops the deleted transmitter and is staged', () async {
    final configs = CylinderConfigRepository();
    final id = await configs.createConfig(diverId: 'diver-1', name: 'Doubles');
    await configs.saveItems(id, [
      CylinderConfigItem(
        id: 'cyl',
        configId: id,
        tankRole: TankRole.twinSet,
        transmitterEquipmentId: 'gps',
        createdAt: now,
        updatedAt: now,
      ),
    ]);
    await db.delete(db.syncRecords).go();
    final before = await (db.select(
      db.cylinderConfigItems,
    )..where((t) => t.id.equals('cyl'))).getSingle();

    await EquipmentRepository().deleteEquipment('gps');

    final after = await (db.select(
      db.cylinderConfigItems,
    )..where((t) => t.id.equals('cyl'))).getSingle();
    expect(after.transmitterEquipmentId, isNull);
    expect(after.updatedAt, greaterThanOrEqualTo(before.updatedAt));
    final staged = await (db.select(
      db.syncRecords,
    )..where((t) => t.entityType.equals('cylinderConfigItems'))).get();
    expect(staged.map((r) => r.recordId), contains('cyl'));
  });
}
