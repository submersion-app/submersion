import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/equipment/domain/catalogue/catalogue_name_match.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_offer.dart';
import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_record.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

/// Which section of the review list a pairing sits in (issue #5196).
enum GearPairKind {
  /// The brand and model name the record exactly; ticked by default.
  sameModel,

  /// A near miss (extra words, or no brand); unticked by default.
  checkThese,
}

/// One existing gear item and the catalogue record it pairs with.
class GearCataloguePair {
  const GearCataloguePair({
    required this.item,
    required this.record,
    required this.kind,
    required this.offer,
  });

  final EquipmentItem item;
  final EquipmentCatalogueRecord record;
  final GearPairKind kind;
  final CatalogueOffer offer;

  /// The item, the record and the fields offered ticked. A record that
  /// later offers more makes a new key, so a dismissed notice comes back.
  String get key {
    final fields = [
      for (final row in offer.rows)
        if (row.startTicked) row.fieldName,
    ]..sort();
    return '${item.id}|${record.id}|${fields.join(',')}';
  }
}

/// Every item in [items] the catalogue can add to, sorted by item name.
///
/// An unlinked item pairs with the one record its brand and model name
/// exactly (Same model), or else with a near miss (Check these): the same
/// maker and a model with extra words (the record sharing the most words;
/// a tie offers nothing), or, with no brand, the one record of the type
/// whose model or alias is its model (or its name). A linked item pairs
/// only with its own record, while its names still name it and the record
/// has a value for a field the item has empty. Records the diver said are
/// not the item are never offered.
List<GearCataloguePair> findGearCataloguePairs(
  List<EquipmentItem> items,
  EquipmentCatalogue catalogue,
) {
  final pairs = [for (final item in items) ?_pairFor(item, catalogue)];
  return pairs..sort((a, b) {
    final byName = compareTextForSort(a.item.name, b.item.name);
    return byName != 0 ? byName : a.item.id.compareTo(b.item.id);
  });
}

GearCataloguePair? _pairFor(EquipmentItem item, EquipmentCatalogue catalogue) {
  final linked = item.catalogueId;
  if (linked != null) {
    final record = catalogue.byId(linked);
    if (record == null ||
        item.catalogueAnswers.notSame.contains(record.id) ||
        !catalogueNamesRecord(item, record, catalogue)) {
      return null;
    }
    final offer = offerFor(item, record);
    if (offer.tickedByDefault == 0) return null;
    return GearCataloguePair(
      item: item,
      record: record,
      kind: GearPairKind.sameModel,
      offer: offer,
    );
  }
  final (record, kind) = _match(item, catalogue);
  if (record == null || kind == null) return null;
  return GearCataloguePair(
    item: item,
    record: record,
    kind: kind,
    offer: offerFor(item, record),
  );
}

(EquipmentCatalogueRecord?, GearPairKind?) _match(
  EquipmentItem item,
  EquipmentCatalogue catalogue,
) {
  final notSame = item.catalogueAnswers.notSame;
  final brand = catalogueComparableText(item.brand);
  final model = catalogueComparableText(item.model);
  if (brand != null) {
    final exact = catalogue.resolve(item.type, brand, model);
    if (exact != null && !notSame.contains(exact.id)) {
      return (exact, GearPairKind.sameModel);
    }
    if (model == null) return (null, null);
    final near = _mostSharedWords(model, [
      for (final entry in catalogue.recordsOf(item.type, brand))
        if (entry.sameMaker && !notSame.contains(entry.record.id)) entry.record,
    ]);
    return (near, near == null ? null : GearPairKind.checkThese);
  }
  final key = catalogueNameKey(model ?? item.name);
  if (key.isEmpty) return (null, null);
  final found = [
    for (final entry in catalogue.recordsOf(item.type, null))
      if (!notSame.contains(entry.record.id) &&
          [
            entry.record.model,
            ...entry.record.aliases,
          ].any((name) => catalogueNameKey(name) == key))
        entry.record,
  ];
  return found.length == 1
      ? (found.single, GearPairKind.checkThese)
      : (null, null);
}

/// The record whose model or alias shares the most words with [model]
/// under the extra-words rule, or null when none does or two tie.
EquipmentCatalogueRecord? _mostSharedWords(
  String model,
  List<EquipmentCatalogueRecord> records,
) {
  final mine = catalogueNameWords(model).toSet();
  EquipmentCatalogueRecord? best;
  var bestScore = 0;
  var tied = false;
  for (final record in records) {
    var score = 0;
    for (final name in [record.model, ...record.aliases]) {
      if (!catalogueExtraWordsMatch(model, name)) continue;
      final shared = catalogueNameWords(name).toSet().intersection(mine);
      if (shared.length > score) score = shared.length;
    }
    if (score == 0) continue;
    if (score > bestScore) {
      (best, bestScore, tied) = (record, score, false);
    } else if (score == bestScore) {
      tied = true;
    }
  }
  return tied ? null : best;
}
