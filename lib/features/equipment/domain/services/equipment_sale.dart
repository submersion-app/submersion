import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

/// Whether [a] is the built-in buyer's name, not a diver's own field that
/// shares the key.
bool isBuyerAttribute(EquipmentAttribute a) =>
    !a.isCustom && a.key == EquipmentAttrKeys.buyer;

/// [item] as it may be saved, for its sale (issue #6254): only Sold gear has
/// a buyer or a sale price, and a currency is there exactly when a price is,
/// the purchase currency when none was given. A price of zero is a real one:
/// the gear was given away.
///
/// Returns [item] itself when nothing has to change.
EquipmentItem withSaleRules(EquipmentItem item) {
  if (!item.isSold) {
    final hasBuyerName = item.attributes.any(isBuyerAttribute);
    if (!hasBuyerName &&
        item.buyerBuddyId == null &&
        item.buyerDiveCenterId == null &&
        item.salePrice == null &&
        item.saleCurrency == null) {
      return item;
    }
    return item.copyWith(
      clearSale: true,
      attributes: hasBuyerName
          ? [
              for (final a in item.attributes)
                if (!isBuyerAttribute(a)) a,
            ]
          : null,
    );
  }
  final price = item.salePrice;
  if (price == null) {
    if (item.saleCurrency == null) return item;
    return item.copyWith(
      clearSale: true,
      buyerBuddyId: item.buyerBuddyId,
      buyerDiveCenterId: item.buyerDiveCenterId,
    );
  }
  if (item.saleCurrency?.trim().isNotEmpty ?? false) return item;
  return item.copyWith(saleCurrency: item.purchaseCurrency);
}
