import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/fill_gas_kind.dart';

/// A fill card (issue #6093) for a test, priced in euros unless told
/// otherwise.
EquipmentItem fillCard({
  String id = 'c1',
  String name = 'Nitrox card',
  String? diverId,
  FillGasKind? kind = FillGasKind.nitrox,
  int? capacity = 8,
  int? other,
  double? price,
  String currency = 'EUR',
  DateTime? bought,
  DateTime? expires,
  EquipmentStatus status = EquipmentStatus.active,
  String? sellerDiveCenterId,
}) {
  EquipmentAttribute attr(String key, {double? number, String? text}) =>
      EquipmentAttribute(
        id: '$id-$key',
        equipmentId: id,
        key: key,
        valueNum: number,
        valueText: text,
      );
  return EquipmentItem(
    id: id,
    diverId: diverId,
    name: name,
    type: EquipmentType.fillCard,
    status: status,
    purchaseDate: bought,
    purchasePrice: price,
    purchaseCurrency: currency,
    sellerDiveCenterId: sellerDiveCenterId,
    attributes: [
      if (capacity != null)
        attr(EquipmentAttrKeys.fillCapacity, number: capacity.toDouble()),
      if (kind != null) attr(EquipmentAttrKeys.fillGasKind, text: kind.name),
      if (other != null)
        attr(EquipmentAttrKeys.otherFillsUsed, number: other.toDouble()),
      if (expires != null)
        attr(
          EquipmentAttrKeys.expiresOn,
          number: DateTime.utc(
            expires.year,
            expires.month,
            expires.day,
          ).millisecondsSinceEpoch.toDouble(),
        ),
    ],
  );
}
