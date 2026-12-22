import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_gear_index.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

const _quad = EquipmentCatalogueRecord(
  id: 'lumo-quad',
  manufacturer: 'Lumo',
  model: 'Quad',
  type: EquipmentType.light,
);

final _catalogue = EquipmentCatalogue(
  EquipmentCatalogueFile(
    format: 1,
    generatedAt: DateTime.utc(2026, 11, 30),
    records: const [_quad],
  ),
);

EquipmentItem _item(
  String id, {
  String? catalogueId = 'lumo-quad',
  String brand = 'Lumo',
  String model = 'Quad',
  EquipmentStatus status = EquipmentStatus.active,
}) => EquipmentItem(
  id: id,
  name: id,
  type: EquipmentType.light,
  brand: brand,
  model: model,
  catalogueId: catalogueId,
  status: status,
);

void main() {
  test('groups linked items by their record', () {
    final index = catalogueGearIndex([
      _item('a'),
      _item('b', status: EquipmentStatus.sold),
      _item('c', catalogueId: null),
    ], _catalogue);
    expect(index.keys, ['lumo-quad']);
    expect(index['lumo-quad']!.map((i) => i.id), ['a', 'b']);
  });

  test('leaves out an item renamed away from its record', () {
    final index = catalogueGearIndex([
      _item('a', model: 'Something else'),
    ], _catalogue);
    expect(index, isEmpty);
  });

  test('leaves out a record this catalogue copy lacks', () {
    final index = catalogueGearIndex([
      _item('a', catalogueId: 'gone-record'),
    ], _catalogue);
    expect(index, isEmpty);
  });
}
