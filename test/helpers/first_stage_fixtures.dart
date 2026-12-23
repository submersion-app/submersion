import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_component.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

/// A gear item with curated [attrs] (text or number by key), for the tests
/// of a regulator set and its first stages (issue #5807).
EquipmentItem gearWith(
  String id,
  EquipmentType type, {
  Map<String, Object> attrs = const {},
  String? name,
  String? brand,
  String? model,
  EquipmentStatus status = EquipmentStatus.active,
}) => EquipmentItem(
  id: id,
  name: name ?? id,
  type: type,
  brand: brand,
  model: model,
  status: status,
  attributes: [
    for (final MapEntry(:key, :value) in attrs.entries)
      EquipmentAttribute.curated(
        equipmentId: id,
        key: key,
        valueText: value is String ? value : null,
        valueNum: value is num ? value.toDouble() : null,
      ),
  ],
);

/// [parent] made of [parts], in their order.
List<EquipmentComponent> partsOf(String parent, List<EquipmentItem> parts) => [
  for (final (index, part) in parts.indexed)
    EquipmentComponent(
      id: 'part-$parent-${part.id}',
      parentEquipmentId: parent,
      componentEquipmentId: part.id,
      sortOrder: index,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
      component: part,
    ),
];

/// An item's curated attributes as plain values, by key.
Map<String, Object?> curatedValues(EquipmentItem item) => {
  for (final a in item.attributes)
    if (!a.isCustom) a.key: a.valueText ?? a.valueNum,
};
