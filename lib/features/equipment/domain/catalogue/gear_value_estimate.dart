import 'package:collection/collection.dart';

import 'package:submersion/features/equipment/domain/catalogue/catalogue_attribute_keys.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_offer.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

/// The values the app may estimate from a similar model (issue #5145). The
/// catalogue only carries a weight or buoyancy a maker states for the whole
/// model, so many items have none; these two feed totals and the buoyancy
/// model, where a marked estimate beats an empty field.
const Set<String> gearEstimableKeys = {
  EquipmentAttrKeys.dryWeightKg,
  EquipmentAttrKeys.buoyancyKg,
};

/// A value offered for an empty field, and the catalogue model it comes from.
class GearValueEstimate {
  const GearValueEstimate({
    required this.key,
    required this.value,
    required this.source,
  });

  final String key;

  /// In canonical units (kg).
  final double value;
  final EquipmentCatalogueRecord source;
}

/// The number stored for [key] on [item], or null.
double? _numberOf(EquipmentItem item, String key) => item.attributes
    .firstWhereOrNull((a) => !a.isCustom && a.key == key)
    ?.valueNum;

/// Whether [item]'s value for [key] is an estimate it took: marked in its
/// catalogue answers, and still the figure that was taken.
bool isGearValueEstimated(EquipmentItem item, String key) =>
    item.catalogueAnswers.estimateFor(key, _numberOf(item, key)) != null;

/// The closest catalogue model's [key] for [item], or null.
///
/// Only an empty field (or one holding an estimate) is offered one. The
/// candidates are records of the item's type that carry the value, other
/// than the item's own linked record and records the diver said are not
/// this item. They rank by the same maker first, then by how many of the
/// item's curated spec values they share, then by catalogue order, so the
/// same item always gets the same pick. A candidate must share the maker or
/// at least one spec value: nothing in common is no estimate, never a guess.
GearValueEstimate? estimateGearValue(
  EquipmentItem item,
  EquipmentCatalogue catalogue,
  String key,
) {
  if (!gearEstimableKeys.contains(key)) return null;
  if (_numberOf(item, key) != null && !isGearValueEstimated(item, key)) {
    return null;
  }
  final specKeys = [
    for (final def in catalogueAttributeDefs(item.type))
      if (!gearEstimableKeys.contains(def.key)) def.key,
  ];
  final mine = <String, Object>{
    for (final specKey in specKeys)
      specKey: ?catalogueComparableValue(
        item.attributes.firstWhereOrNull(
          (a) => !a.isCustom && a.key == specKey,
        ),
      ),
  };
  ({EquipmentCatalogueRecord record, double value, int score})? best;
  for (final (:record, :sameMaker) in catalogue.recordsOf(
    item.type,
    item.brand,
  )) {
    if (record.id == item.catalogueId) continue;
    if (item.catalogueAnswers.notSame.contains(record.id)) continue;
    final value = record.attributeFor(key)?.valueNum;
    if (value == null || !value.isFinite) continue;
    var matches = 0;
    for (final MapEntry(key: specKey, value: wanted) in mine.entries) {
      if (catalogueComparableValue(record.attributeFor(specKey)) == wanted) {
        matches++;
      }
    }
    if (!sameMaker && matches == 0) continue;
    // Maker first: a same-maker candidate outranks any other maker's.
    final score = (sameMaker ? 1 << 16 : 0) + matches;
    if (best == null || score > best.score) {
      best = (record: record, value: value, score: score);
    }
  }
  if (best == null) return null;
  return GearValueEstimate(key: key, value: best.value, source: best.record);
}
