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
  final chosen = [
    for (final row in offer.rows)
      if (ticked.contains(row.fieldName)) row,
  ];
  // A ticked brand or model is taken only while it still holds the value
  // the offer showed.
  bool takes(CatalogueOfferFieldKind kind, String? current) => chosen.any(
    (row) =>
        row.kind == kind && catalogueComparableText(current) == row.itemValue,
  );
  final brand = takes(CatalogueOfferFieldKind.brand, item.brand)
      ? record.manufacturer
      : item.brand;
  final model = takes(CatalogueOfferFieldKind.model, item.model)
      ? record.model
      : item.model;

  EquipmentAttribute? curated(String key) =>
      item.attributes.firstWhereOrNull((a) => !a.isCustom && a.key == key);
  // Each ticked attribute whose value is still the one the offer showed,
  // as the record states it.
  final taken = <String, EquipmentAttribute>{
    for (final row in chosen)
      if (row.kind == CatalogueOfferFieldKind.attribute)
        if (record.attributeFor(row.fieldName) case final value?)
          if (catalogueComparableValue(curated(row.fieldName)) == row.itemValue)
            row.fieldName: value.copyWith(
              id:
                  curated(row.fieldName)?.id ??
                  EquipmentAttribute.curatedId(item.id, row.fieldName),
              equipmentId: item.id,
            ),
  };
  final attributes = [
    for (final attr in item.attributes)
      if (!attr.isCustom && taken.containsKey(attr.key))
        taken[attr.key]!
      else
        attr,
    for (final entry in taken.entries)
      if (curated(entry.key) == null) entry.value,
  ];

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
