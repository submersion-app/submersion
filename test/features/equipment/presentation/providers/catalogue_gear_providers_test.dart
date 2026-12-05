import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/catalogue_gear_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_catalogue_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_providers.dart';

/// In your gear reads the whole gear list (issue #5301): every status, and
/// items shared with the diver as well as their own.
void main() {
  test('indexes sold, wanted and shared items by their record', () async {
    final catalogue = EquipmentCatalogue(
      EquipmentCatalogueFile(
        format: 1,
        generatedAt: DateTime.utc(2026, 11, 30),
        records: const [
          EquipmentCatalogueRecord(
            id: 'lumo-quad',
            manufacturer: 'Lumo',
            model: 'Quad',
            type: EquipmentType.light,
          ),
        ],
      ),
    );
    EquipmentItem item(String id, EquipmentStatus status, {String? diver}) =>
        EquipmentItem(
          id: id,
          diverId: diver,
          name: id,
          type: EquipmentType.light,
          brand: 'Lumo',
          model: 'Quad',
          catalogueId: 'lumo-quad',
          status: status,
        );
    final container = ProviderContainer(
      overrides: [
        allEquipmentProvider.overrideWith(
          (ref) async => [
            item('sold', EquipmentStatus.sold),
            item('wanted', EquipmentStatus.wanted),
            item('shared', EquipmentStatus.active, diver: 'buddy'),
          ],
        ),
        // Active gear alone would leave the sold and wanted items out.
        activeEquipmentProvider.overrideWith(
          (ref) async => [item('shared', EquipmentStatus.active)],
        ),
        equipmentCatalogueProvider.overrideWith((ref) async => catalogue),
      ],
    );
    addTearDown(container.dispose);

    final index = await container.read(catalogueGearByRecordProvider.future);
    expect(index['lumo-quad']!.map((i) => i.id), ['sold', 'wanted', 'shared']);
  });
}
