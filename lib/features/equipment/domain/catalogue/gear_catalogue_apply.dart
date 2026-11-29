import 'package:collection/collection.dart';

import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_offer.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

/// [item] with the review of [offer] applied (issue #5196), by the gear
/// editor's rules (`holdGearCatalogueReview`).
///
/// Each ticked field is set while it still holds the value [offer] showed
/// beside the record's, so a value changed since the offer was made stays.
/// The item is linked to the record, the empty or estimated fields left
/// unticked are declined for it, and an estimate that now equals the
/// record's value is no longer marked one.
EquipmentItem gearItemWithCatalogueApplied(
  EquipmentItem item,
  CatalogueOffer offer,
  Set<String> ticked,
) {
  final record = offer.record;
  var brand = item.brand;
  var model = item.model;
  final attributes = [...item.attributes];
  int indexOf(String key) =>
      attributes.indexWhere((a) => !a.isCustom && a.key == key);

  for (final row in offer.rows) {
    if (!ticked.contains(row.fieldName)) continue;
    switch (row.kind) {
      case CatalogueOfferFieldKind.brand:
        if (catalogueComparableText(brand) == row.itemValue) {
          brand = record.manufacturer;
        }
      case CatalogueOfferFieldKind.model:
        if (catalogueComparableText(model) == row.itemValue) {
          model = record.model;
        }
      case CatalogueOfferFieldKind.attribute:
        final index = indexOf(row.fieldName);
        final current = index < 0 ? null : attributes[index];
        final value = record.attributeFor(row.fieldName);
        if (value == null ||
            catalogueComparableValue(current) != row.itemValue) {
          continue;
        }
        final next = value.copyWith(
          id:
              current?.id ??
              EquipmentAttribute.curatedId(item.id, row.fieldName),
          equipmentId: item.id,
        );
        if (index < 0) {
          attributes.add(next);
        } else {
          attributes[index] = next;
        }
    }
  }

  final declined = [
    for (final row in offer.rows)
      if (row.startTicked && !ticked.contains(row.fieldName)) row.fieldName,
  ];
  final settled = record.attributes.keys
      .where(
        (key) =>
            catalogueComparableValue(record.attributeFor(key)) ==
            catalogueComparableValue(
              attributes.firstWhereOrNull((a) => !a.isCustom && a.key == key),
            ),
      )
      .fold(item.catalogueAnswers, (kept, key) => kept.withoutEstimate(key));
  return item.copyWith(
    brand: brand,
    model: model,
    attributes: attributes,
    catalogueId: record.id,
    catalogueAnswers: settled.withDeclined(record.id, declined),
  );
}
