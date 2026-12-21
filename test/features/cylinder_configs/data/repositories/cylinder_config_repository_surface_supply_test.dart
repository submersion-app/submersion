import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/cylinder_configs/data/repositories/cylinder_config_repository.dart';
import 'package:submersion/features/cylinder_configs/domain/entities/cylinder_config_item.dart';

import '../../../../helpers/test_database.dart';

/// A configuration's Surface Supply item stores no cylinder data, as a
/// dive's hose row does not (issue #5753).
void main() {
  setUp(() async => setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  test('a hose item is saved with no size, material or pressure', () async {
    final repo = CylinderConfigRepository();
    final id = await repo.createConfig(name: 'Hookah');
    final at = DateTime(2026, 12, 19);
    await repo.saveItems(id, [
      CylinderConfigItem(
        id: '',
        configId: id,
        tankRole: TankRole.surfaceSupply,
        volumeL: 12,
        workingPressureBar: 232,
        tankMaterial: TankMaterial.steel,
        o2Percent: 32,
        defaultStartPressureBar: 200,
        createdAt: at,
        updatedAt: at,
      ),
      CylinderConfigItem(
        id: '',
        configId: id,
        tankRole: TankRole.pony,
        volumeL: 3,
        createdAt: at,
        updatedAt: at,
      ),
    ]);

    final items = (await repo.getConfigById(id))!.items;
    final hose = items.singleWhere((i) => i.tankRole == TankRole.surfaceSupply);
    expect(hose.volumeL, isNull);
    expect(hose.workingPressureBar, isNull);
    expect(hose.tankMaterial, isNull);
    expect(hose.defaultStartPressureBar, isNull);
    expect(hose.o2Percent, 32);
    expect(items.singleWhere((i) => i.tankRole == TankRole.pony).volumeL, 3);
  });
}
